package cjgui

/// Replaces the bound source through the original native/caret handoff. Each
/// collaborator retires its own proof at the same binding boundary.
class CjguiWindowTextSessionLifecycle {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let instanceToken: Int64
    private let textBinding: CjguiWindowTextBinding
    private let caretInput: CjguiWindowCaretInput
    private let selectionCompletionPublication: CjguiSelectionCompletionPublication
    private let composition: CjguiWindowComposition
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let initialTextFocus: CjguiWindowInitialTextFocus
    private let selectionPaintState: CjguiWindowSelectionPaintState
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let focusRequests: CjguiWindowFocusRequests
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let focusRegistration: CjguiWindowFocusRegistration
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let selectionGeometry: CjguiWindowSelectionGeometryState
    private let selectionInput: CjguiWindowSelectionInput
    private let detachedSourceReading: CjguiWindowDetachedSourceReading
    private let textOwnerOperations: CjguiWindowTextOwnerOperations

    init(nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome, instanceToken: Int64,
        textBinding: CjguiWindowTextBinding, caretInput: CjguiWindowCaretInput,
        selectionCompletionPublication: CjguiSelectionCompletionPublication, composition: CjguiWindowComposition,
        ownerHandoff: CjguiWindowOwnerHandoff, initialTextFocus: CjguiWindowInitialTextFocus,
        selectionPaintState: CjguiWindowSelectionPaintState, activationPrefixGate: CjguiMacActivationPrefixGate,
        focusRequests: CjguiWindowFocusRequests, candidateCancellation: CjguiWindowCandidateCancellation,
        focusRegistration: CjguiWindowFocusRegistration, textSessionCounters: CjguiWindowTextSessionCounters,
        selectionGeometry: CjguiWindowSelectionGeometryState, selectionInput: CjguiWindowSelectionInput,
        detachedSourceReading: CjguiWindowDetachedSourceReading, textOwnerOperations: CjguiWindowTextOwnerOperations) {
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.instanceToken = instanceToken
        this.textBinding = textBinding
        this.caretInput = caretInput
        this.selectionCompletionPublication = selectionCompletionPublication
        this.composition = composition
        this.ownerHandoff = ownerHandoff
        this.initialTextFocus = initialTextFocus
        this.selectionPaintState = selectionPaintState
        this.activationPrefixGate = activationPrefixGate
        this.focusRequests = focusRequests
        this.candidateCancellation = candidateCancellation
        this.focusRegistration = focusRegistration
        this.textSessionCounters = textSessionCounters
        this.selectionGeometry = selectionGeometry
        this.selectionInput = selectionInput
        this.detachedSourceReading = detachedSourceReading
        this.textOwnerOperations = textOwnerOperations
    }

    func bindRangeTextSession(nodeId: Int64, semanticId: String, source: CjguiRangeTextSource,
        sink: CjguiRangeTextEditSink, resourceId: Int64, nodeKind: Int64,
        materializeLimit!: Int64 = 65536, compositionArbitration!: Bool = false,
        materializeUtf16Limit!: Int64 = 0): CjguiTextSession {
        this.releaseTextSession()
        return textBinding.bindSource(nativeLifetime, nativeOutcome, nodeId, semanticId, source, sink, resourceId,
            nodeKind, materializeLimit, compositionArbitration, materializeUtf16Limit)
    }

    func releaseTextSession(): Unit {
        caretInput.retireResidentTextSource()
        selectionCompletionPublication.forgetNativeSourceLease()
        composition.retirePointerPresentationCommit()
        ownerHandoff.retire("text_binding_retired")
        if (!this.prepareTextSessionUnbind()) { return }
        // A pre-scene focus ticket belongs to the retiring session. The new
        // owner can reuse the same local mirror and selection revisions.
        initialTextFocus.clear()
        selectionCompletionPublication.clear()
        selectionCompletionPublication.resetInstallation()
        selectionPaintState.retire()
        activationPrefixGate.cancel()
        focusRequests.clearPairedReveal()
        candidateCancellation.cancel("text_binding_changed")
        focusRegistration.releaseInstalledSourceBinding()
        textBinding.retireBoundSource(nativeLifetime, textSessionCounters, composition, caretInput)
        selectionGeometry.resetBinding()
        textBinding.clearSourceIdentity()
        textBinding.clearPresentation()
        composition.retirePresentation()
        textSessionCounters.reset()
        composition.resetBindingCounters()
        selectionInput.resetForOpen()
        textBinding.advanceNativeEpoch()
        textBinding.declareNative(nativeLifetime, nativeOutcome)
    }

    func prepareTextSessionUnbind(): Bool {
        if (nativeLifetime.sessionToken == 0u64) {
            return true
        }
        detachedSourceReading.clear()
        if (!textOwnerOperations.retryHeldCaretOwnerReceipt()) { return false }
        let settled = caretInput.finish(3u32, ownerHandoff)
        let status = internalRendererCancelCaretPrefix(nativeLifetime.sessionToken, UInt64(instanceToken), textBinding.nativeEpoch)
        let retained = caretInput.collectRecovery()
        return settled && status == CJGUI_INTERNAL_RENDERER_OK && retained
    }
}
