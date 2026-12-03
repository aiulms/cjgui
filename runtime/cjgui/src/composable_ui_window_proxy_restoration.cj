package cjgui

/// Reconciles a refused native text edit with the accepted mirror. The window
/// can refresh twice, and the target is resolved from the scene after those refreshes.
class CjguiWindowProxyRestoration {
    private let proxyRecovery: CjguiWindowProxyRecovery
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let candidateBasis: CjguiWindowCandidateBasis
    private let textBinding: CjguiWindowTextBinding
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let projectedFocus: CjguiWindowFocusState
    private let scenes: CjguiWindowScenePublication
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let presentSettlement: CjguiWindowPresentSettlement
    private let focusPublication: CjguiWindowFocusPublication
    private let focusRegistration: CjguiWindowFocusRegistration
    private let installedSource: CjguiWindowInstalledSource
    private let instanceToken: Int64

    init(proxyRecovery: CjguiWindowProxyRecovery, projectionRefresh: CjguiWindowProjectionRefresh,
        candidateBasis: CjguiWindowCandidateBasis, textBinding: CjguiWindowTextBinding,
        nativeLifetime: CjguiWindowNativeLifetime, projectedFocus: CjguiWindowFocusState,
        scenes: CjguiWindowScenePublication, textSessionCounters: CjguiWindowTextSessionCounters,
        presentSettlement: CjguiWindowPresentSettlement, focusPublication: CjguiWindowFocusPublication,
        focusRegistration: CjguiWindowFocusRegistration, installedSource: CjguiWindowInstalledSource,
        instanceToken: Int64) {
        this.proxyRecovery = proxyRecovery
        this.projectionRefresh = projectionRefresh
        this.candidateBasis = candidateBasis
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.projectedFocus = projectedFocus
        this.scenes = scenes
        this.textSessionCounters = textSessionCounters
        this.presentSettlement = presentSettlement
        this.focusPublication = focusPublication
        this.focusRegistration = focusRegistration
        this.installedSource = installedSource
        this.instanceToken = instanceToken
    }

    func recover(refresh: CjguiWindowRefreshDriver): Unit {
        let (visualTarget, ownedTarget, ownedSingleLine) = match (this.begin()) {
            case Some(target) => target
            case None => return
        }
        if (visualTarget) {
            refresh.requestRefresh()
            let _ = refresh.refreshIfNeeded()
        }
        let calibration = match (this.calibrate(visualTarget, ownedTarget, ownedSingleLine)) {
            case Some(value) => value
            case None => return
        }
        if (calibration.refreshProjection) {
            refresh.requestRefresh()
            let _ = refresh.refreshIfNeeded()
        }
        this.restore(visualTarget, ownedTarget, ownedSingleLine, calibration)
    }

    func begin(): ?(Bool, Bool, Bool) {
        if (!proxyRecovery.isPending() || !nativeLifetime.isOpen) { return None }
        let attempt = proxyRecovery.beginAttempt(nativeLifetime.isOpen, textBinding.nativeEpoch, textBinding.session,
            (textBinding.surface.nodeId, textBinding.surface.resourceId, textBinding.surface.nodeKind),
            (textBinding.presentation.nodeId, textBinding.presentation.resourceId), presentSettlement.hasPending(),
            { => projectionRefresh.acceptedOwnerIsCurrent() },
            { phase => projectionRefresh.traceRefusedProxyRecovery(proxyRecovery, textBinding, phase) }, { => noteOwnedTextSessionRestoreFailure() })
        return match (attempt) {
            case CjguiWindowProxyRecoveryAttempt.Restore(visual, owned, singleLine) => Some((visual, owned, singleLine))
            case CjguiWindowProxyRecoveryAttempt.Refresh =>
                projectionRefresh.requestForProxyRecovery(proxyRecovery, textBinding, candidateBasis)
                None
            case CjguiWindowProxyRecoveryAttempt.Wait => None
        }
    }

    func calibrate(visualTarget: Bool, ownedTarget: Bool, ownedSingleLine: Bool): ?CjguiWindowProxyRecoveryCalibration {
        let calibration = proxyRecovery.calibrate(textBinding.session, visualTarget, ownedTarget, ownedSingleLine)
        if (calibration.isNone()) { noteOwnedTextSessionRestoreFailure() }
        return calibration
    }

    func restore(visualTarget: Bool, ownedTarget: Bool, ownedSingleLine: Bool,
        calibration: CjguiWindowProxyRecoveryCalibration): Unit {
        let restoredSession = calibration.session
        // Refresh can settle a different scene or return with no new frame.
        // Use the live target, binding and focus at their existing read points.
        let target = match (proxyRecovery.resolveTarget(scenes.input, visualTarget)) {
            case Some(value) => value
            case None =>
                proxyRecovery.retireUnlessFocused(projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
                return
        }
        if (restoredSession.isSome() && !visualTarget && target.value != calibration.mirrorText) {
            textSessionCounters.noteRestoreFailure()
            if (ownedSingleLine) {
                projectionRefresh.requestForProxyRecovery(proxyRecovery, textBinding, candidateBasis)
            } else {
                projectionRefresh.request()
            }
            return
        }
        let (restoreStart, restoreEnd) = proxyRecovery.selectionFor(visualTarget, ownedTarget, restoredSession,
            textBinding.session, textBinding.surface.nodeId, projectedFocus.selectionStart, projectedFocus.selectionEnd)
        let acceptedUnits = cjguiUtf16Length(target.value)
        if (restoreStart < 0 || restoreEnd < restoreStart || restoreEnd > acceptedUnits) {
            textSessionCounters.noteRestoreFailure()
            return
        }
        var recoveredBasis: ?CjguiInstalledRangeBasis = None
        if (target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            internalRendererSourceRangeSupported() && textBinding.rangeDeltaDeliveryEnabled) {
            if (let Some(session) <- restoredSession) {
                let basisNonce = installedSource.nextNonce()
                recoveredBasis = session.freezeInstalledRangeBasis(basisNonce,
                    UInt64(instanceToken), textBinding.nativeEpoch)
                let basis = match (recoveredBasis) { case Some(b) => b; case None => return }
                if (basis.text != target.value || internalRendererArmInstalledRange(nativeLifetime.sessionToken, basis,
                    UInt64(scenes.input.version), UInt64(target.nodeId), target.resourceId) != CJGUI_INTERNAL_RENDERER_OK) { return }
            }
        }
        let (restored, selectedStart, selectedEnd) = proxyRecovery.restoreProxy(target.value, visualTarget,
            restoreStart, restoreEnd, acceptedUnits, { => (nativeLifetime.sessionToken, scenes.input.version) },
            { => (projectedFocus.selectionStart, projectedFocus.selectionEnd) })
        if (restored) {
            if (let Some(session) <- restoredSession) {
                // A visual proxy's restored selection is fragment-local UTF-16, not
                // mirror coordinates; the session keeps its own rebased selection.
                let confirmStart = if (visualTarget) { -1 } else { selectedStart }
                let confirmEnd = if (visualTarget) { -1 } else { selectedEnd }
                if (!session.confirmProxyRestored(calibration.receiptEpoch, calibration.receiptMirror,
                    selectionStart16: confirmStart, selectionEnd16: confirmEnd)) {
                    projectionRefresh.traceRefusedProxyRecovery(proxyRecovery, textBinding, "receipt_refused", receiptEpoch: calibration.receiptEpoch,
                        receiptMirror: calibration.receiptMirror, sourceVersion: calibration.sourceVersion)
                    textSessionCounters.noteRestoreFailure()
                    if (ownedSingleLine) {
                        projectionRefresh.requestForProxyRecovery(proxyRecovery, textBinding, candidateBasis)
                    } else {
                        projectionRefresh.request()
                    }
                    return
                }
                if (let Some(basis) <- recoveredBasis) {
                    if (!focusRegistration.finishInstalledRangeBasis(session, basis, scenes.input.version,
                        target.nodeId, target.resourceId)) {
                        internalRendererCancelInstalledRange(nativeLifetime.sessionToken, basis.nonce)
                        textSessionCounters.noteRestoreFailure()
                        projectionRefresh.request()
                        return
                    }
                }
                projectionRefresh.traceRefusedProxyRecovery(proxyRecovery, textBinding, "receipt_accepted", receiptEpoch: calibration.receiptEpoch,
                    receiptMirror: calibration.receiptMirror, sourceVersion: calibration.sourceVersion)
                textSessionCounters.noteRestore()
            }
            proxyRecovery.complete()
            projectedFocus.recordSelection(selectedStart, selectedEnd)
            focusPublication.recordInteraction()
            return
        }
        // Still focused on the same identity: keep the intent for the next
        // bounded attempt. Otherwise the dirty proxy no longer belongs to this
        // target and the normal staging path is authoritative.
        if (let Some(basis) <- recoveredBasis) { internalRendererCancelInstalledRange(nativeLifetime.sessionToken, basis.nonce) }
        proxyRecovery.retireUnlessFocused(projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    private func noteOwnedTextSessionRestoreFailure(): Unit {
        let session = match (textBinding.session) {
            case Some(owned) => owned
            case None => return
        }
        if (session.boundNode() == textBinding.surface.nodeId && session.awaitingCalibration()) {
            textSessionCounters.noteRestoreFailure()
        }
    }
}
