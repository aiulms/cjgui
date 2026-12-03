package cjgui

import std.collection.*
import std.env.*

/// Candidate-preparation tracing, preserve-basis revalidation and the exact
/// pointer/selection/caret staging steps of one prepared candidate.
///
/// These helpers own no window state. Every fact they read arrives as an
/// argument, and the only facts they would otherwise write are returned to the
/// caller: the bounded input-link trace counter comes back as an UInt64 and the
/// passive-selection leaves already reported stay an ArrayList the window owns.
/// Nothing here allocates a closure.

/// The native proxy-recovery and owned-session facts that decide whether a
/// prepared body keeps the local text it already carries.
struct CjguiCandidateOwnedTextBasis {
    let proxyRecovery: CjguiWindowProxyRecovery
    let ownedTextNodeId: Int64
    let ownedTextResourceId: Int64
    let ownedTextNodeKind: Int64
    let hasOwnedTextSession: Bool
    let awaitingCalibration: Bool

    init(proxyRecovery: CjguiWindowProxyRecovery, ownedTextNodeId: Int64, ownedTextResourceId: Int64,
        ownedTextNodeKind: Int64, hasOwnedTextSession: Bool, awaitingCalibration: Bool) {
        this.proxyRecovery = proxyRecovery
        this.ownedTextNodeId = ownedTextNodeId
        this.ownedTextResourceId = ownedTextResourceId
        this.ownedTextNodeKind = ownedTextNodeKind
        this.hasOwnedTextSession = hasOwnedTextSession
        this.awaitingCalibration = awaitingCalibration
    }

    /// A refusal deliberately leaves the owner version unchanged. That is not
    /// proof that the speculative native body was accepted. Preserve hints must
    /// retire with the refusal, including packets prepared before it; recovery
    /// then installs the real owner-backed value and receipt.
    func mayPreserveActiveLocalText(node: CjguiComposableUiLayoutNode,
        recentLocalText: Bool, ownerStableText: Bool): Bool {
        if (proxyRecovery.targets(node)) {
            return false
        }
        if (node.nodeId == ownedTextNodeId && node.resourceId == ownedTextResourceId &&
            node.nodeKind == ownedTextNodeKind) {
            if (hasOwnedTextSession && awaitingCalibration) { return false }
        }
        return recentLocalText || ownerStableText
    }
}

/// The window facts one CJGUI_MODAL_FLOW line orders. `modalReturns` stays a
/// reference because its own bounded sequence counter advances per line.
struct CjguiCandidateModalTraceBasis {
    let modalReturns: CjguiWindowModalReturn
    let layerFocus: CjguiWindowLayerFocus
    let ownedTextSession: ?CjguiTextSession
    let sessionToken: UInt64
    let acceptedSceneVersion: Int64
    let focus: (Int64, Int64, Int64)
    let textSessionBindingEpoch: UInt64
    let ownedTextNodeId: Int64
    let ownedTextResourceId: Int64
    let ownedTextNodeKind: Int64

    init(modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        ownedTextSession: ?CjguiTextSession, sessionToken: UInt64, acceptedSceneVersion: Int64,
        focus: (Int64, Int64, Int64), textSessionBindingEpoch: UInt64, ownedTextNodeId: Int64,
        ownedTextResourceId: Int64, ownedTextNodeKind: Int64) {
        this.modalReturns = modalReturns
        this.layerFocus = layerFocus
        this.ownedTextSession = ownedTextSession
        this.sessionToken = sessionToken
        this.acceptedSceneVersion = acceptedSceneVersion
        this.focus = focus
        this.textSessionBindingEpoch = textSessionBindingEpoch
        this.ownedTextNodeId = ownedTextNodeId
        this.ownedTextResourceId = ownedTextResourceId
        this.ownedTextNodeKind = ownedTextNodeKind
    }
}

func cjguiCandidateTracePreparedScenePacket(candidate: CjguiComposableUiPreparedCandidate,
    traceEnabled: Bool): Unit {
    if (!traceEnabled) { return }
    let previousNodes = candidate.packet.previousNodes
    var index: Int64 = 0
    while (index < candidate.packet.preparedNodeCount()) {
        let packetNode = candidate.packet.preparedNode(index)
        if (packetNode.shouldPrepare) {
            let node = packetNode.node
            let previousScope = if (index < previousNodes.size) {
                candidate.packet.previousInputScopes.codeFor(previousNodes[index].inputScopeId)
            } else { 0u64 }
            let currentScope = packetNode.nativeNode.inputScope
            var reason = "new_index"
            var previousRect = ""
            var previousClip = ""
            if (index < previousNodes.size) {
                let previous = previousNodes[index]
                previousRect = "${previous.bounds.x},${previous.bounds.y},${previous.bounds.width},${previous.bounds.height}"
                previousClip = "${previous.clip.x},${previous.clip.y},${previous.clip.width},${previous.clip.height}"
                if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previous, node)) {
                    if (CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(previous) && CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)) {
                        reason = "identity"
                    } else if (!CjguiComposableUiProjectionComparison.sameRect(previous.bounds, node.bounds)) {
                        reason = "rect"
                    } else if (!CjguiComposableUiProjectionComparison.sameRect(previous.clip, node.clip)) {
                        reason = "clip"
                    } else if (!CjguiComposableUiProjectionComparison.sameStyle(previous.style, node.style)) {
                        reason = "style"
                    } else { reason = "runs" }
                } else if (previousScope != currentScope) {
                    reason = "scope"
                } else { reason = "focused_editor" }
            }
            println("CJGUI_SCENE_WRITE index=${index} nodeId=${node.nodeId} kind=${node.nodeKind} " +
                "layerKind=[${node.layerKind}] reason=${reason} " +
                "prev=[${previousRect}] cur=[${node.bounds.x},${node.bounds.y},${node.bounds.width}," +
                "${node.bounds.height}] prev_clip=[${previousClip}] cur_clip=[${node.clip.x}," +
                "${node.clip.y},${node.clip.width},${node.clip.height}] neutral=${CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)} " +
                "scope=${previousScope}->${currentScope} reuse_candidate=false")
        }
        index += 1
    }
}

func cjguiCandidatePreparedPreserveBasisStillMatches(candidate: CjguiComposableUiPreparedCandidate,
    hasOwnerRevision: Bool, lastAcceptedBusinessOwnerRevision: Int64, pending: CjguiWindowLocalTextValue,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
    ownedText: CjguiCandidateOwnedTextBasis): Bool {
    if (candidate.packet.preparedNodeCount() == 0) { return true }
    if (hasOwnerRevision != candidate.packet.preparedNode(0).preserveHasOwnerRevisionProvider) { return false }
    for (index in 0..candidate.packet.preparedNodeCount()) {
        let packetNode = candidate.packet.preparedNode(index)
        if (packetNode.preserveOwnerRevisionBasis != lastAcceptedBusinessOwnerRevision ||
            packetNode.preserveHasOwnerRevisionProvider != hasOwnerRevision ||
            packetNode.pendingTextNodeIdBasis != pending.nodeId ||
            packetNode.pendingTextResourceIdBasis != pending.resourceId ||
            packetNode.pendingTextNodeKindBasis != pending.nodeKind ||
            packetNode.pendingTextValueBasis != pending.value ||
            packetNode.pendingTextOwnerRevisionBasis != pending.revision) { return false }
        let node = packetNode.node
        let preservesOwnerStableText = node.nodeId == focusedNodeId && cjguiPreservesOwnerStableText(
            candidate.previousScene.nodeForId(node.nodeId), node, lastAcceptedBusinessOwnerRevision,
            candidate.businessOwnerRevision, focusedNodeId, focusedResourceId, focusedNodeKind)
        let preservesRecentLocalText = node.nodeId == pending.nodeId &&
            node.resourceId == pending.resourceId && node.nodeKind == pending.nodeKind &&
            cjguiEditableTextFocusKind(node.nodeKind) && node.value == pending.value &&
            focusedNodeId == node.nodeId && focusedResourceId == node.resourceId &&
            focusedNodeKind == node.nodeKind && cjguiLocalTextOwnerRevisionMatches(hasOwnerRevision,
            pending.revision, candidate.businessOwnerRevision) &&
            cjguiSameFocusedTextBinding(candidate.previousScene.nodeForId(node.nodeId), node,
                focusedNodeId, focusedResourceId, focusedNodeKind)
        if (ownedText.mayPreserveActiveLocalText(node, preservesRecentLocalText, preservesOwnerStableText) !=
            packetNode.preservesActiveLocalText) { return false }
    }
    return true
}

func cjguiCandidateSelectionIsCurrent(value: CjguiComposableUiCandidateSelectionProjection,
    ownedTextSession: ?CjguiTextSession): Bool {
    let session = match (ownedTextSession) { case Some(result) => result; case None => return false }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(result) => result;
        case None => return false
    }
    return value.mappingIdentity.size > 0 && cjguiSameSourceChoice(value.selection, selected) &&
        session.selectionTicketMatches(value.semantic)
}

func cjguiCandidateStagePointerPresentationProjection(candidate: CjguiComposableUiPreparedCandidate,
    commit: ?CjguiPointerPresentationCommit, sessionToken: UInt64, instanceToken: Int64,
    textSessionBindingEpoch: UInt64, nativeSceneVersion: Int64, focus: (Int64, Int64, Int64),
    inputLinkTraceEnabled: Bool, ownedTextSession: ?CjguiTextSession, traceRows: UInt64): UInt64 {
    let pendingCommit = match (commit) {
        case Some(value) => value
        case None => return traceRows
    }
    if (!candidate.nativeStaged || candidate.selectionTransfer.isSome() || candidate.modalReturn.isSome() ||
        candidate.session != sessionToken || candidate.bindingEpoch != textSessionBindingEpoch ||
        candidate.previousScene.version != nativeSceneVersion ||
        candidate.focus != focus ||
        pendingCommit.origin.session != candidate.session ||
        pendingCommit.origin.window != UInt64(instanceToken)) { return traceRows }
    var rows = traceRows
    let proposed: ?CjguiComposableUiCandidateSelectionProjection = if (let Some(declaration) <- candidate.candidateSelection) {
        declaration.projection
    } else { None }
    let projection = match (proposed) {
        case Some(value) => value
        case None =>
            if (inputLinkTraceEnabled) {
                rows = cjguiCandidateTraceInputLink("pointer_presentation_projection", "reason=no_projection " +
                    "ticket=${pendingCommit.decision.ticket} preparation=${candidate.preparationId} " +
                    "scene=${candidate.paintScene.version}", inputLinkTraceEnabled, sessionToken, rows)
            }
            return rows
    }
    if (!pendingCommit.matchesProjection(projection, candidate.bindingEpoch) ||
        !cjguiCandidateSelectionIsCurrent(projection, ownedTextSession)) {
        if (inputLinkTraceEnabled) {
            rows = cjguiCandidateTraceInputLink("pointer_presentation_projection", "reason=selection_mismatch " +
                "ticket=${pendingCommit.decision.ticket} preparation=${candidate.preparationId} " +
                "scene=${candidate.paintScene.version} " +
                "choice=${projection.selection.version}:${projection.selection.revision}:" +
                "${projection.selection.anchorByte}:${projection.selection.focusByte} target=${projection.targetNodeId}",
                inputLinkTraceEnabled, sessionToken, rows)
        }
        return rows
    }
    let target = candidate.paintScene.nodeForId(projection.targetNodeId)
    if (target.nodeId != projection.targetNodeId || target.resourceId != projection.targetResourceId ||
        target.nodeKind != projection.targetNodeKind || target.value != projection.targetBody) { return rows }
    let status = internalRendererStagePointerPresentationProjection(pendingCommit, candidate.preparationId,
        UInt64(candidate.previousScene.version), UInt64(candidate.paintScene.version))
    if (inputLinkTraceEnabled) {
        rows = cjguiCandidateTraceInputLink("pointer_presentation_projection", "status=${status} " +
            "ticket=${pendingCommit.decision.ticket} terminal_scene=${pendingCommit.origin.scene} " +
            "preparation=${candidate.preparationId} " +
            "base_scene=${candidate.previousScene.version} scene=${candidate.paintScene.version} target=${target.nodeId}",
            inputLinkTraceEnabled, sessionToken, rows)
    }
    return rows
}

func cjguiCandidateTracePassiveSelectionLeaf(leaf: String,
    value: CjguiComposableUiCandidateSelectionProjection, leaves: ArrayList<String>,
    sessionToken: UInt64): Unit {
    if (getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) { return }
    for (seen in leaves) { if (seen == leaf) { return } }
    if (leaves.size >= 16) { return }
    leaves.add(leaf)
    let oldMirror = match (value.sourceCompletion) { case Some(v) => v.semantic.mirrorRevision; case None => -1 }
    let oldContext = match (value.sourceCompletion) { case Some(v) => v.semantic.contextEpoch; case None => -1 }
    let oldTransfer = match (value.sourceCompletion) { case Some(v) => v.transferId; case None => 0u64 }
    getStdOut().writeln("CJGUI_PASSIVE_SELECTION mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
        "session=${sessionToken} leaf=${leaf} source_transfer=${oldTransfer} " +
        "owner_version=${value.selection.version} owner_revision=${value.selection.revision} " +
        "old_context=${oldContext} context=${value.semantic.contextEpoch} " +
        "old_mirror=${oldMirror} mirror=${value.semantic.mirrorRevision} " +
        "node=${value.targetNodeId} local_anchor16=${value.localAnchor16} local_focus16=${value.localFocus16}")
    getStdOut().flush()
}

func cjguiCandidateSelectionNeedsInstall(value: CjguiComposableUiCandidateSelectionProjection,
    ownerHandoffCurrent: Bool, previous: ?CjguiComposableUiCandidateSelectionProjection,
    leaves: ArrayList<String>, sessionToken: UInt64): Bool {
    if (ownerHandoffCurrent) {
        return true
    }
    let source = match (value.sourceCompletion) {
        case Some(result) => result;
        case None => cjguiCandidateTracePassiveSelectionLeaf("source_missing_no_install", value, leaves,
            sessionToken); return false
    }
    let needs = previous.isNone() || previous.getOrThrow().mappingIdentity != value.mappingIdentity ||
        source.targetNodeId != value.targetNodeId || source.targetResourceId != value.targetResourceId ||
        source.targetNodeKind != value.targetNodeKind || source.targetBody != value.targetBody ||
        source.targetSelectionStart16 != min(value.localAnchor16, value.localFocus16) ||
        source.targetSelectionEnd16 != max(value.localAnchor16, value.localFocus16)
    let semanticChanged = source.semantic.contextEpoch != value.semantic.contextEpoch ||
        source.semantic.mirrorRevision != value.semantic.mirrorRevision ||
        source.semantic.contentVersion != value.semantic.contentVersion ||
        source.semantic.sourceVersion != value.semantic.sourceVersion ||
        source.semantic.selectionRevision != value.semantic.selectionRevision
    cjguiCandidateTracePassiveSelectionLeaf(if (needs) { "install_required" }
        else if (semanticChanged) { "semantic_changed_no_install" } else { "reuse_same_semantic" }, value,
        leaves, sessionToken)
    return needs
}

// An accepted global choice may move to another SourceMap fragment while its
// original navigation is still pending. This is not that key's result.
func cjguiCandidateRetainedCaretProjectionInput(projected: CjguiComposableUiCandidateSelectionProjection,
    source: CjguiInstalledSelectionCompletion, input: ?InternalRendererInputProvenance,
    head: ?CjguiVisualInputIntent, sessionToken: UInt64): ?InternalRendererInputProvenance {
    let headValue = match (head) { case Some(v) => v; case None => return None }
    let inputValue = match (input) { case Some(v) => v; case None => return None }
    let choice = match (headValue.sourceChoice) { case Some(v) => v; case None => return None }
    let original = if (let Some(proof) <- headValue.installedSource) { proof.completed.semantic }
        else { headValue.sourceTicket.semantic }
    let target = projected.semantic
    if (headValue.confirmationSource.isSome() || inputValue.sequence != headValue.sequence ||
        inputValue.previousSequence != headValue.previousSequence ||
        inputValue.sessionGeneration != headValue.rendererSessionGeneration ||
        source.rendererSessionGeneration != inputValue.sessionGeneration || source.windowSession != sessionToken ||
        !cjguiSameSourceChoice(choice, source.sourceSelection) || !cjguiSameSourceChoice(choice, projected.selection) ||
        original.contextEpoch != target.contextEpoch || original.contentVersion != target.contentVersion ||
        original.sourceVersion != target.sourceVersion || original.selectionRevision != target.selectionRevision ||
        source.semantic.contextEpoch != target.contextEpoch ||
        source.semantic.contentVersion != target.contentVersion || source.semantic.sourceVersion != target.sourceVersion ||
        source.semantic.selectionRevision != target.selectionRevision ||
        internalRendererCaretInputWasRetired(sessionToken, inputValue)) { return None }
    return Some(inputValue)
}

func cjguiCandidateSelectionCompletionStillCurrent(value: CjguiInstalledSelectionCompletion,
    current: ?CjguiInstalledSelectionCompletion): Bool {
    let actual = match (current) {
        case Some(result) => result;
        case None => return false
    }
    return actual.windowSession == value.windowSession && actual.rendererSessionGeneration == value
        .rendererSessionGeneration && actual.windowInstanceToken == value.windowInstanceToken &&
        actual.transferId == value.transferId && actual.targetBindingEpoch == value.targetBindingEpoch &&
        actual.targetProxyGeneration == value.targetProxyGeneration && actual.targetSelectionRevision == value
        .targetSelectionRevision
}

func cjguiCandidateTraceSelectionDecoration(completion: CjguiInstalledSelectionCompletion, phase: String,
    status: Int32, inputLinkTraceEnabled: Bool, sessionToken: UInt64, nativeSceneVersion: Int64,
    traceRows: UInt64): UInt64 {
    if (getVariable("CJGUI_SELECTION_DECORATION_TRACE").isSome()) {
        return cjguiCandidateTraceInputLink("selection_decoration", "phase=${phase} status=${status} " +
            "transfer=${completion.transferId} owner_revision=${completion.sourceSelection.revision} " +
            "scene=${nativeSceneVersion} node=${completion.targetNodeId}",
            inputLinkTraceEnabled, sessionToken, traceRows)
    }
    return traceRows
}

func cjguiCandidatePublishAcceptedSelectionDecoration(window: CjguiComposableUiWindow,
    completion: CjguiInstalledSelectionCompletion,
    acceptedCandidateSelection: ?CjguiCandidateSelectionDeclaration,
    provider: ?CjguiComposableUiSelectionDecorationProvider, renderedScene: CjguiComposableUiScene,
    sessionToken: UInt64, nativeSceneVersion: Int64, inputLinkTraceEnabled: Bool,
    traceRows: UInt64): (Bool, UInt64) {
    if (!cjguiCandidateSelectionCompletionStillCurrent(completion, window.installedSelectionCompletion())) {
        return (false, traceRows)
    }
    var rows = traceRows
    let prior = match (acceptedCandidateSelection) {
        case Some(value) => match (value.projection) { case Some(p) => p; case None =>
            rows = cjguiCandidateTraceSelectionDecoration(completion, "no_accepted_projection", -1,
                inputLinkTraceEnabled, sessionToken, nativeSceneVersion, rows)
            return (false, rows) }
        case None =>
            rows = cjguiCandidateTraceSelectionDecoration(completion, "no_accepted_candidate", -1,
                inputLinkTraceEnabled, sessionToken, nativeSceneVersion, rows)
            return (false, rows)
    }
    let activeProvider = match (provider) {
        case Some(value) => value; case None => return (false, rows)
    }
    let decoration = match (activeProvider.acceptedSelectionDecoration(completion)) {
        case Some(value) => value
        case None =>
            rows = cjguiCandidateTraceSelectionDecoration(completion, "provider_declined", -1,
                inputLinkTraceEnabled, sessionToken, nativeSceneVersion, rows)
            return (false, rows)
    }
    if (!cjguiCandidateSelectionCompletionStillCurrent(completion, window.installedSelectionCompletion())) {
        return (false, rows)
    }
    let nodes = window.acceptedSceneNodes()
    if (getVariable("CJGUI_SELECTION_DECORATION_TRACE").isSome()) {
        for (fragment in decoration.fragments) {
            let node = renderedScene.nodeForId(fragment.nodeId)
            if (node.nodeId != fragment.nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
                node.value != fragment.body) {
                rows = cjguiCandidateTraceInputLink("selection_decoration_fragment",
                    "transfer=${completion.transferId} " +
                    "expected_node=${fragment.nodeId} actual_node=${node.nodeId} kind=${node.nodeKind} " +
                    "expected_bytes=${fragment.body.size} actual_bytes=${node.value.size}",
                    inputLinkTraceEnabled, sessionToken, rows)
                break
            }
        }
    }
    let status = internalRendererStageAcceptedSelectionDecoration(sessionToken, completion, decoration,
        nativeSceneVersion, prior.mappingIdentity, nodes)
    rows = cjguiCandidateTraceSelectionDecoration(completion,
        if (decoration.mappingIdentity == prior.mappingIdentity) { "stage" } else { "mapping_changed" }, status,
        inputLinkTraceEnabled, sessionToken, nativeSceneVersion, rows)
    return (status == CJGUI_INTERNAL_RENDERER_OK, rows)
}

func cjguiCandidateInstalledCaretOrigin(candidate: CjguiComposableUiPreparedCandidate,
    value: CjguiComposableUiCandidateSelectionProjection): Array<Int64> {
    return cjguiCandidateCaretInstalledOrigin(value, candidate.bindingEpoch, candidate.session,
        candidate.selectionTransfer.isSome())
}

func cjguiCandidateStageCandidateCaret(candidate: CjguiComposableUiPreparedCandidate,
    preparationId: UInt64, instanceToken: Int64): Int32 {
    let declaration = match (candidate.candidateSelection) { case Some(value) => value; case None => return CJGUI_INTERNAL_RENDERER_OK }
    let projection = declaration.projection
    if (let Some(value) <- projection) {
        let target = candidate.paintScene.nodeForId(value.targetNodeId)
        if (target.nodeId != value.targetNodeId || target.resourceId != value.targetResourceId ||
            target.nodeKind != value.targetNodeKind) { return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID }
        if (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            return internalRendererStageCandidateCaret(candidate.session, preparationId,
                UInt64(candidate.paintScene.version), 1u8, value.targetNodeId, value.localCaretByte, value.affinity,
                cjguiCandidateCaretIdentity(value, UInt64(instanceToken), candidate.bindingEpoch),
                cjguiCandidateInstalledCaretOrigin(candidate, value))
        }
        if (target.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT &&
            target.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID
        }
        // Editable text obtains caret geometry from the installed input
        // proxy/selection transfer. Clear only the static declaration;
        // prepareCandidateSelection still installs and completes B.
    }
    return internalRendererStageCandidateCaret(candidate.session, preparationId,
        UInt64(candidate.paintScene.version), 0u8, -1, -1, 2u32,
        Array<UInt64>(12, repeat: 0u64), Array<Int64>(16, repeat: 0))
}

func cjguiCandidateSynchronousNodeTextPreserves(node: CjguiComposableUiLayoutNode,
    candidate: CjguiComposableUiPreparedCandidate, hasBusinessOwnerRevisionProvider: Bool,
    lastAcceptedBusinessOwnerRevision: Int64, pending: CjguiWindowLocalTextValue, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, ownedText: CjguiCandidateOwnedTextBasis): Bool {
    let previous = candidate.previousScene.nodeForId(node.nodeId)
    let preservesOwnerStableText = node.nodeId == focusedNodeId && cjguiPreservesOwnerStableText(
        previous, node, lastAcceptedBusinessOwnerRevision, candidate.businessOwnerRevision,
        focusedNodeId, focusedResourceId, focusedNodeKind)
    let preservesRecentLocalText = node.nodeId == pending.nodeId &&
        node.resourceId == pending.resourceId && node.nodeKind == pending.nodeKind &&
        cjguiEditableTextFocusKind(node.nodeKind) && node.value == pending.value &&
        focusedNodeId == node.nodeId && focusedResourceId == node.resourceId && focusedNodeKind == node.nodeKind &&
        cjguiLocalTextOwnerRevisionMatches(hasBusinessOwnerRevisionProvider, pending.revision,
            candidate.businessOwnerRevision) &&
        cjguiSameFocusedTextBinding(previous, node, focusedNodeId, focusedResourceId, focusedNodeKind)
    return ownedText.mayPreserveActiveLocalText(node, preservesRecentLocalText, preservesOwnerStableText)
}

// One bounded diagnostic stream orders candidate facts, accepted focus, owner
// calibration and native receipts. It never advances a session.
func cjguiCandidateTraceInputLink(stage: String, details: String, inputLinkTraceEnabled: Bool,
    sessionToken: UInt64, traceRows: UInt64): UInt64 {
    if (!inputLinkTraceEnabled || traceRows > 4096u64) { return traceRows }
    let rows = traceRows + 1u64
    if (rows > 4096u64) {
        getStdOut().writeln("CJGUI_INPUT_LINK stage=truncated source=owner")
        return rows
    }
    let generation = cjguiInputLinkTraceGeneration(sessionToken)
    getStdOut().writeln("CJGUI_INPUT_LINK session=${sessionToken} generation=${generation} stage=${stage} " +
        "ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} ${details}")
    return rows
}

func cjguiCandidateTraceFallbackCandidate(stage: UInt32, status: Int32,
    candidate: CjguiComposableUiPreparedCandidate, transfer: UInt64, extra: UInt64,
    preparationHandoffTraceEnabled: Bool, handoff: ?CjguiOwnerSelectionHandoff, sessionToken: UInt64): Unit {
    if (!preparationHandoffTraceEnabled) { return }
    if (handoff.isNone()) { return }
    var identity = 0u64; var owner: Int64 = -1; var context: Int64 = -1
    var start = UInt64.Max; var end = UInt64.Max
    if (let Some(value) <- handoff) {
        identity = value.identity; owner = value.presentationBefore.version; context = value.context
        if (let Some(source) <- value.sourceCompletion) {
            if (source.sourceStartByte >= 0) { start = UInt64(source.sourceStartByte) }
            if (source.sourceEndByte >= 0) { end = UInt64(source.sourceEndByte) }
        }
    }
    let flags = (if (candidate.nativeStaged) { 1u64 } else { 0u64 }) | (extra << 1)
    let actualTransfer = if (transfer != 0u64) { transfer }
        else if (let Some(value) <- candidate.selectionTransfer) { value.context.candidate.transferId }
        else { 0u64 }
    internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), identity,
        candidate.preparationId, stage, status, UInt64(candidate.previousScene.version),
        UInt64(candidate.paintScene.version), UInt64(candidate.requestEpoch), candidate.bindingEpoch,
        actualTransfer, owner, context, 0u64, 0u64, start, end, flags)
}

func cjguiCandidateTraceFallbackReject(status: Int32, reason: String,
    transfer: ?CjguiCandidateSelectionTransfer, preparationHandoffTraceEnabled: Bool,
    handoff: ?CjguiOwnerSelectionHandoff, sessionToken: UInt64, nativeSceneVersion: Int64,
    refreshRequestEpoch: Int64, textSessionBindingEpoch: UInt64): Unit {
    if (!preparationHandoffTraceEnabled) { return }
    if (handoff.isNone()) { return }
    var identity = 0u64; var owner: Int64 = -1; var context: Int64 = -1
    if (let Some(value) <- handoff) {
        identity = value.identity; owner = value.presentationBefore.version; context = value.context
    }
    let transferId = if (let Some(value) <- transfer) { value.context.candidate.transferId } else { 0u64 }
    let reasonCode = if (reason == "candidate_selection_superseded") { 1u64 }
        else if (reason == "drawable_preparation_failed") { 2u64 }
        else if (reason == "prepared_candidate_exception") { 3u64 }
        else if (reason == "scroll_origin_anchor_superseded") { 4u64 }
        else { 0u64 }
    internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), identity,
        0u64, 13u32, status, UInt64(nativeSceneVersion), 0u64, UInt64(refreshRequestEpoch),
        textSessionBindingEpoch, transferId, owner, context, 0u64, 0u64, UInt64.Max, UInt64.Max, reasonCode)
}

func cjguiCandidateTraceFallbackAccepted(scene: Int64, base: Int64, request: Int64,
    transfer: ?CjguiCandidateSelectionTransfer, preparationHandoffTraceEnabled: Bool,
    handoff: ?CjguiOwnerSelectionHandoff, sessionToken: UInt64, textSessionBindingEpoch: UInt64): Unit {
    if (!preparationHandoffTraceEnabled) { return }
    if (let Some(value) <- handoff) {
        let transferId = if (let Some(item) <- transfer) { item.context.candidate.transferId } else { 0u64 }
        internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), value.identity,
            0u64, 20u32, CJGUI_INTERNAL_RENDERER_OK, UInt64(base), UInt64(scene), UInt64(request),
            textSessionBindingEpoch, transferId, value.presentationBefore.version, value.context,
            0u64, 0u64, UInt64.Max, UInt64.Max, 0u64)
    }
}

func cjguiCandidateTraceModalReturn(stage: String, details: String,
    basis: CjguiCandidateModalTraceBasis): Unit {
    if (!basis.modalReturns.traceEnabled() || basis.modalReturns.traceSequence() > 2048u64) { return }
    let modalTraceSequence = basis.modalReturns.nextTraceSequence()
    if (basis.modalReturns.traceSequence() > 2048u64) {
        getStdOut().writeln("CJGUI_MODAL_FLOW seq=${modalTraceSequence} stage=trace_limit truncated=true")
        getStdOut().flush()
        return
    }
    var calibration = false
    var composition = false
    var mirrorVersion: Int64 = -1
    var sourceVersion: Int64 = -1
    if (let Some(session) <- basis.ownedTextSession) {
        calibration = session.awaitingCalibration()
        composition = session.hasComposition()
        let mirror = session.mirrorSnapshot()
        mirrorVersion = mirror.contentVersion; sourceVersion = mirror.sourceVersion
    }
    let (focusNodeId, focusResourceId, focusNodeKind) = basis.focus
    getStdOut().writeln("CJGUI_MODAL_FLOW seq=${modalTraceSequence} " +
        "ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} session=${basis.sessionToken} stage=${stage} " +
        "accepted=${basis.acceptedSceneVersion} focus=${focusNodeId}:${focusResourceId}:${focusNodeKind} " +
        "active=[${basis.layerFocus.modalLayerId()}] anchor=${basis.layerFocus.restoreNodeId()} binding=${basis.textSessionBindingEpoch} " +
        "owned=${basis.ownedTextNodeId}:${basis.ownedTextResourceId}:${basis.ownedTextNodeKind} " +
        "calibration=${calibration} composition=${composition} mirror=${mirrorVersion} source=${sourceVersion} " +
        "restore=${basis.modalReturns.restoreId()}:${basis.modalReturns.outcome()} ${details}")
    getStdOut().flush()
}

func cjguiCandidateTraceModalCandidate(stage: String, root: CjguiComposableUiNode,
    scene: CjguiComposableUiScene, basis: CjguiCandidateModalTraceBasis): Unit {
    if (!basis.modalReturns.traceEnabled()) { return }
    let layer = cjguiTopModalFocusLayer(root)
    if (basis.layerFocus.modalLayerId().isEmpty() && layer.isNone()) { return }
    let candidate = match (layer) {
        case Some(value) => "modal=[${value.layerId()}] candidate_anchor=${value.layerAnchorNodeId()} initial=${value.layerInitialFocusNodeId()}"
        case None => "modal=[] candidate_anchor=-1 initial=-1"
    }
    cjguiCandidateTraceModalReturn(stage, "candidate=${scene.version} root=${root.nodeId} ${candidate}", basis)
}