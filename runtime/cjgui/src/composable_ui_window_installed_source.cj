package cjgui

import std.env.*

/// The accepted window/binding facts used to prepare or install one source range.
struct CjguiInstalledSourceFacts {
    let session: UInt64
    let window: Int64
    let scene: CjguiComposableUiScene
    let bindingEpoch: UInt64
    let source: ?CjguiTextSession
    let sourceNode: Int64
    let sourceResource: Int64
    let sourceKind: Int64
    let previewNode: Int64
    let previewResource: Int64
    let isOpen: Bool
    let deliversDelta: Bool

    init(session: UInt64, window: Int64, scene: CjguiComposableUiScene, bindingEpoch: UInt64,
        source: ?CjguiTextSession, sourceNode: Int64, sourceResource: Int64, sourceKind: Int64,
        previewNode: Int64, previewResource: Int64, isOpen: Bool, deliversDelta: Bool) {
        this.session = session
        this.window = window
        this.scene = scene
        this.bindingEpoch = bindingEpoch
        this.source = source
        this.sourceNode = sourceNode
        this.sourceResource = sourceResource
        this.sourceKind = sourceKind
        this.previewNode = previewNode
        this.previewResource = previewResource
        this.isOpen = isOpen
        this.deliversDelta = deliversDelta
    }
}

/// Owns ordinary install candidates and the native selection-bearing return
/// from a preview to the actual source proxy. Generation advances on receipts.
class CjguiWindowInstalledSource {
    private var installedRangeNonceSequence: UInt64 = 0u64
    private var installedRangeSessionGeneration: UInt64 = 0u64
    private var installedRangeCandidate: ?CjguiInstalledRangeBasis = None
    private var installedRangeCandidateRequest: Int64 = -1
    private var installedRangeCandidateScene: Int64 = -1
    private var pendingSourceHandoffBasis: ?CjguiInstalledRangeBasis = None
    private var pendingSourceHandoffScene: Int64 = -1
    private var pendingSourceHandoffExpectedBinding: UInt64 = 0u64
    private var pendingSourceHandoffExpectedNode: Int64 = -1
    private var pendingSourceHandoffExpectedResource: Int64 = -1
    private var pendingSourceHandoffSelectionConfirmed: Bool = false
    private var selectionAdoptTraceCount: UInt64 = 0u64

    func generation(): UInt64 { return installedRangeSessionGeneration }
    func adoptGeneration(generation: UInt64): Unit { installedRangeSessionGeneration = generation }
    func hasPendingHandoff(): Bool { return pendingSourceHandoffBasis.isSome() }

    func nextNonce(): UInt64 {
        installedRangeNonceSequence += 1u64
        return installedRangeNonceSequence
    }

    func resetBinding(): Unit {
        clearRestoreCandidate()
        installedRangeSessionGeneration = 0u64
    }

    func discardRestoreBasis(): Unit { installedRangeCandidate = None }

    func clearRestoreCandidate(): Unit {
        installedRangeCandidate = None
        installedRangeCandidateRequest = -1
    }

    private func resetPendingSourceHandoff(): Unit {
        pendingSourceHandoffBasis = None
        pendingSourceHandoffScene = -1
        pendingSourceHandoffExpectedBinding = 0u64
        pendingSourceHandoffExpectedNode = -1
        pendingSourceHandoffExpectedResource = -1
        pendingSourceHandoffSelectionConfirmed = false
    }

    func confirmSourceHandoffSelection(sessionToken: UInt64, session: CjguiTextSession,
        selectionStart16: Int64, selectionEnd16: Int64): Bool {
        let basis = match (pendingSourceHandoffBasis) { case Some(value) => value; case None => return true }
        if (selectionStart16 < 0 || selectionEnd16 < selectionStart16 || selectionEnd16 > 4294967295 ||
            internalRendererConfirmSourceHandoffSelection(sessionToken, basis.nonce,
                UInt32(selectionStart16), UInt32(selectionEnd16)) != CJGUI_INTERNAL_RENDERER_OK ||
            !session.refreshInstalledRangeHandoffSelectionTicket(basis)) { return false }
        pendingSourceHandoffSelectionConfirmed = true
        return true
    }

    func basisForRestore(sessionToken: UInt64, session: CjguiTextSession, requestId: Int64,
        installScene: Int64, instanceToken: Int64, textSessionBindingEpoch: UInt64): ?CjguiInstalledRangeBasis {
        if (installedRangeCandidateRequest != requestId || installedRangeCandidateScene != installScene ||
            installedRangeCandidate.isNone()) {
            if (let Some(previous) <- installedRangeCandidate) {
                internalRendererCancelInstalledRange(sessionToken, previous.nonce)
            }
            installedRangeNonceSequence += 1u64
            installedRangeCandidate = session.freezeInstalledRangeBasis(installedRangeNonceSequence,
                UInt64(instanceToken), textSessionBindingEpoch)
            installedRangeCandidateRequest = requestId
            installedRangeCandidateScene = installScene
        }
        return installedRangeCandidate
    }

    func clearPendingSourceHandoff(sessionToken: UInt64, ownedTextSession: ?CjguiTextSession): Unit {
        if (let Some(basis) <- pendingSourceHandoffBasis) {
            let _ = internalRendererCancelSourceHandoff(sessionToken, basis.nonce)
            if (let Some(session) <- ownedTextSession) {
                session.rollbackStagedInstalledRangeBasis(basis.nonce)
            }
        }
        resetPendingSourceHandoff()
    }

    func preparePendingSourceHandoff(facts: CjguiInstalledSourceFacts, selectionRestorePending: Bool): Bool {
        let scene = facts.scene
        let window = facts.window
        let bindingEpoch = facts.bindingEpoch
        let ownedTextSession = facts.source
        if (!facts.isOpen || !internalRendererInstalledRangeSupported() || !facts.deliversDelta ||
            facts.previewNode < 0 || facts.previewResource < 0 ||
            facts.sourceNode < 0 || facts.sourceKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            bindingEpoch == 0xffffffffffffffffu64) { return false }
        let session = match (ownedTextSession) { case Some(s) => s; case None => return false }
        if (!session.isBound() || session.hasComposition() || selectionRestorePending) { return false }
        let source = scene.nodeForId(facts.sourceNode)
        let preview = scene.nodeForId(facts.previewNode)
        if (source.nodeId != facts.sourceNode || source.resourceId != facts.sourceResource ||
            source.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            preview.nodeId != facts.previewNode ||
            preview.resourceId != facts.previewResource || preview.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            scene.version < 0) { return false }
        if (let Some(existing) <- pendingSourceHandoffBasis) {
            if (existing.binding == bindingEpoch + 1u64 &&
                pendingSourceHandoffScene == scene.version &&
                pendingSourceHandoffExpectedBinding == bindingEpoch &&
                pendingSourceHandoffExpectedNode == facts.previewNode &&
                pendingSourceHandoffExpectedResource == facts.previewResource &&
                session.installedRangeHandoffBasisCurrent(existing)) { return true }
            clearPendingSourceHandoff(facts.session, ownedTextSession)
        }
        if (installedRangeNonceSequence == 0xffffffffffffffffu64) { return false }
        installedRangeNonceSequence += 1u64
        let futureBinding = bindingEpoch + 1u64
        let basis = match (session.freezeInstalledRangeHandoffBasis(installedRangeNonceSequence,
            UInt64(window), futureBinding)) {
            case Some(value) => value
            case None => return false
        }
        if (basis.text != source.value || internalRendererArmSourceHandoff(facts.session, basis,
            UInt64(scene.version), UInt64(facts.sourceNode), facts.sourceResource,
            bindingEpoch, UInt64(facts.previewNode), facts.previewResource,
            UInt32(CJGUI_COMPOSABLE_UI_TEXT)) != CJGUI_INTERNAL_RENDERER_OK) {
            session.rollbackStagedInstalledRangeBasis(basis.nonce)
            return false
        }
        pendingSourceHandoffSelectionConfirmed = false
        pendingSourceHandoffBasis = Some(basis)
        pendingSourceHandoffScene = scene.version
        pendingSourceHandoffExpectedBinding = bindingEpoch
        pendingSourceHandoffExpectedNode = facts.previewNode
        pendingSourceHandoffExpectedResource = facts.previewResource
        return true
    }

    func finishPendingSourceHandoff(pairPrefixPending: Bool, facts: CjguiInstalledSourceFacts,
        selectionRestorePending: Bool, binding: CjguiWindowTextBinding,
        declareBinding: () -> Int32): Unit {
        if (pairPrefixPending) { return }
        let basis = match (pendingSourceHandoffBasis) { case Some(value) => value; case None => return }
        // A focus-only event can install a proxy receipt before the same click's
        // accepted selection event is dispatched. Do not activate against that
        // earlier caret revision; kind 33 confirms the readback and owner ticket.
        if (!pendingSourceHandoffSelectionConfirmed) { return }
        let scene = facts.scene
        let bindingEpoch = facts.bindingEpoch
        let ownedTextSession = facts.source
        let session = match (ownedTextSession) { case Some(s) => s; case None => return }
        if (!facts.isOpen || session.hasComposition() || selectionRestorePending ||
            bindingEpoch != pendingSourceHandoffExpectedBinding ||
            facts.previewNode != pendingSourceHandoffExpectedNode ||
            facts.previewResource != pendingSourceHandoffExpectedResource ||
            scene.version != pendingSourceHandoffScene) {
            clearPendingSourceHandoff(facts.session, ownedTextSession)
            return
        }
        let source = scene.nodeForId(facts.sourceNode)
        if (source.nodeId != facts.sourceNode || source.resourceId != facts.sourceResource ||
            source.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || source.value != basis.text) {
            clearPendingSourceHandoff(facts.session, ownedTextSession)
            return
        }
        let receipt = match (internalRendererInstalledRangeReceipt(facts.session, basis.nonce)) {
            case Some(value) => value
            case None => return
        }
        if (getVariable("CJGUI_SELECTION_ADOPT_TRACE").isSome() && selectionAdoptTraceCount < 16u64) {
            selectionAdoptTraceCount += 1u64
            getStdOut().writeln("CJGUI_HANDOFF_RECEIPT receipt_owner=${receipt.ownerVersion} basis_owner=${basis.ownerVersion} " +
                "receipt_scene=${receipt.installedSceneVersion} pending_scene=${pendingSourceHandoffScene}")
            getStdOut().flush()
        }
        if (receipt.nonce != basis.nonce || receipt.rendererSessionGeneration == 0u64 ||
            receipt.windowInstanceToken != basis.document || receipt.bindingEpoch != basis.binding ||
            receipt.contextEpoch != UInt64(basis.context) || receipt.mirrorRevision != UInt64(basis.mirror) ||
            receipt.ownerVersion != basis.ownerVersion || receipt.installedSceneVersion != UInt64(pendingSourceHandoffScene) ||
            receipt.nodeId != UInt64(facts.sourceNode) || receipt.resourceId != facts.sourceResource ||
            receipt.sourceStartByte != UInt64(basis.sourceStart) || receipt.sourceEndByte != UInt64(basis.sourceEnd) ||
            receipt.proxyGeneration == 0u64 || !session.stageInstalledRangeBasis(basis, receipt.proxyGeneration)) {
            clearPendingSourceHandoff(facts.session, ownedTextSession)
            return
        }
        let activated = internalRendererActivateSourceHandoff(facts.session, basis.nonce,
            receipt.proxyGeneration, receipt.selectionRevision)
        if (activated != CJGUI_INTERNAL_RENDERER_OK || !session.commitStagedInstalledRangeBasis(basis.nonce)) {
            let _ = internalRendererCancelSourceHandoff(facts.session, basis.nonce)
            session.rollbackStagedInstalledRangeBasis(basis.nonce)
            clearPendingSourceHandoff(facts.session, ownedTextSession)
            return
        }
        let priorBinding = binding.beginSourceHandoff(basis.binding)
        let declared = declareBinding()
        let finished = if (declared == CJGUI_INTERNAL_RENDERER_OK) {
            internalRendererFinishSourceHandoff(facts.session, basis.nonce)
        } else { declared }
        if (finished != CJGUI_INTERNAL_RENDERER_OK || !session.finishStagedInstalledRangeBasis(basis.nonce)) {
            // Redeclaration uses the restored binding after native and owner cancellation.
            binding.restoreSourceHandoff(priorBinding)
            let _ = internalRendererCancelSourceHandoff(facts.session, basis.nonce)
            session.rollbackStagedInstalledRangeBasis(basis.nonce)
            declareBinding()
            clearPendingSourceHandoff(facts.session, ownedTextSession)
            return
        }
        installedRangeSessionGeneration = receipt.rendererSessionGeneration
        resetPendingSourceHandoff()
    }

    func finishInstallation(sessionToken: UInt64, session: CjguiTextSession, basis: CjguiInstalledRangeBasis,
        scene: Int64, node: Int64, resource: Int64): Bool {
        let receipt = match (internalRendererInstalledRangeReceipt(sessionToken, basis.nonce)) {
            case Some(r) => r
            case None => return false
        }
        if (receipt.nonce != basis.nonce || receipt.rendererSessionGeneration == 0u64 ||
            receipt.windowInstanceToken != basis.document || receipt.bindingEpoch != basis.binding ||
            receipt.contextEpoch != UInt64(basis.context) || receipt.mirrorRevision != UInt64(basis.mirror) ||
            receipt.ownerVersion != basis.ownerVersion || receipt.installedSceneVersion != UInt64(scene) ||
            receipt.nodeId != UInt64(node) || receipt.resourceId != resource ||
            receipt.sourceStartByte != UInt64(basis.sourceStart) || receipt.sourceEndByte != UInt64(basis.sourceEnd) ||
            !session.activateInstalledRangeBasis(basis, receipt.proxyGeneration)) { return false }
        // Native rechecks nonce, actual proxy, mutation and selection revisions
        // after this pure owner confirmation. This call holds no owner lock.
        let status = internalRendererActivateInstalledRange(sessionToken, basis.nonce,
            receipt.proxyGeneration, receipt.selectionRevision)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            session.abandonInstalledRangeBasis(basis.nonce)
            return false
        }
        installedRangeSessionGeneration = receipt.rendererSessionGeneration
        return true
    }
}
