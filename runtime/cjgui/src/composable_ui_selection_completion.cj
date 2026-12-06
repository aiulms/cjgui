package cjgui

import std.collection.*

import std.env.*

/// Experimental immutable publication of one actual A-to-B installation.
/// Native receipt and owner adoption are captured together, before the next
/// dequeue. This is an observation, not a new selection or write capability.
/// No native pointer or mutable platform object escapes this value.
public class CjguiInstalledSelectionCompletion {
    public let requestId: Int64
    public let windowSession: UInt64
    public let transferId: UInt64
    public let rendererSessionGeneration: UInt64
    public let windowInstanceToken: UInt64
    public let sourceSelection: CjguiSourceSelectionSnapshot
    public let semantic: CjguiTextSelectionTicket
    public let sourceOwnerVersion: Int64
    public let sourceContextEpoch: Int64
    public let sourceMirrorRevision: Int64
    public let sourceStartByte: Int64
    public let sourceEndByte: Int64
    public let sourceNodeId: Int64
    public let sourceBody: String
    public let targetNodeId: Int64
    public let targetResourceId: Int64
    public let targetSceneVersion: Int64
    public let targetProjectionVersion: Int64
    public let targetBindingEpoch: UInt64
    public let targetNodeKind: Int64
    public let targetProxyGeneration: UInt64
    public let targetSelectionRevision: UInt64
    public let targetSelectionStart16: Int64
    public let targetSelectionEnd16: Int64
    public let targetBody: String
    private let actualInstall: Bool
    private let sourceSemantic: CjguiTextSelectionTicket

    init(requestId: Int64, windowSession: UInt64, selected: CjguiSourceSelectionSnapshot,
        semantic: CjguiTextSelectionTicket, candidate: CjguiInternalSelectionTransferCandidate,
        receipt: CjguiInternalSelectionTransferReceipt, sourceBody: String, targetBody: String,
        sourceSemantic!: ?CjguiTextSelectionTicket = None) {
        this.requestId = requestId; this.windowSession = windowSession
        this.transferId = candidate.transferId
        this.rendererSessionGeneration = candidate.sourceRendererSessionGeneration
        this.windowInstanceToken = candidate.sourceWindowInstanceToken
        this.sourceSelection = selected; this.semantic = semantic
        this.sourceSemantic = sourceSemantic ?? semantic
        this.sourceOwnerVersion = candidate.sourceOwnerVersion
        this.sourceContextEpoch = Int64(candidate.sourceContextEpoch)
        this.sourceMirrorRevision = Int64(candidate.sourceMirrorRevision)
        this.sourceStartByte = Int64(candidate.sourceStartByte)
        this.sourceEndByte = Int64(candidate.sourceEndByte)
        this.sourceNodeId = Int64(candidate.sourceNodeId); this.sourceBody = sourceBody
        this.targetNodeId = Int64(receipt.nodeId); this.targetResourceId = receipt.resourceId
        this.targetSceneVersion = Int64(receipt.sceneVersion)
        this.targetProjectionVersion = Int64(receipt.projectionVersion)
        this.targetBindingEpoch = receipt.bindingEpoch; this.targetNodeKind = Int64(receipt.nodeKind)
        this.targetProxyGeneration = receipt.proxyGeneration
        this.targetSelectionRevision = receipt.selectionRevision
        this.targetSelectionStart16 = Int64(receipt.selectionStart16)
        this.targetSelectionEnd16 = Int64(receipt.selectionEnd16); this.targetBody = targetBody
        this.actualInstall = candidate.transferId != 0u64 && receipt.transferId == candidate.transferId &&
            candidate.sourceRendererSessionGeneration != 0u64 && candidate.sourceWindowInstanceToken != 0u64 &&
            receipt.firstResponder == 1u8 && receipt.proxyGeneration != 0u64 &&
            receipt.bindingEpoch != 0u64 && receipt.selectionRevision != 0u64 &&
            receipt.selectionStart16 == (if (candidate.targetAnchor16 <= candidate.targetFocus16) {
                candidate.targetAnchor16 } else { candidate.targetFocus16 }) &&
            receipt.selectionEnd16 == (if (candidate.targetAnchor16 >= candidate.targetFocus16) {
                candidate.targetAnchor16 } else { candidate.targetFocus16 }) &&
            receipt.nodeId == candidate.targetNodeId && receipt.resourceId == candidate.targetResourceId &&
            receipt.nodeKind == candidate.targetNodeKind && receipt.sceneVersion == candidate.targetSceneVersion &&
            receipt.projectionVersion == candidate.targetProjectionVersion
    }

    func matchesOriginalTicket(expected: CjguiTextSelectionTicket): Bool {
        return sourceSemantic.contextEpoch == expected.contextEpoch &&
            sourceSemantic.mirrorRevision == expected.mirrorRevision &&
            sourceSemantic.contentVersion == expected.contentVersion &&
            sourceSemantic.sourceVersion == expected.sourceVersion &&
            sourceSemantic.selectionRevision == expected.selectionRevision
    }

    func matches(selected: CjguiSourceSelectionSnapshot, current: CjguiTextSelectionTicket,
        binding: UInt64, windowSession: UInt64): Bool {
        let frozen = this.sourceSelection
        return actualInstall && this.windowSession == windowSession && targetBindingEpoch == binding &&
            frozen.documentId.size > 0 && frozen.sessionEpoch > 0 &&
            frozen.documentId == selected.documentId && frozen.sessionEpoch == selected.sessionEpoch &&
            frozen.viewGeneration == selected.viewGeneration && frozen.version == selected.version &&
            frozen.revision == selected.revision && frozen.anchorByte == selected.anchorByte &&
            frozen.focusByte == selected.focusByte && sourceOwnerVersion == frozen.version &&
            frozen.revision == semantic.selectionRevision && sourceContextEpoch == sourceSemantic.contextEpoch &&
            sourceMirrorRevision == sourceSemantic.mirrorRevision && frozen.version == semantic.contentVersion &&
            semantic.contextEpoch == current.contextEpoch && semantic.mirrorRevision == current.mirrorRevision &&
            semantic.contentVersion == current.contentVersion && semantic.sourceVersion == current.sourceVersion &&
            semantic.selectionRevision == current.selectionRevision
    }
    func firstMismatch(selected: CjguiSourceSelectionSnapshot, current: CjguiTextSelectionTicket,
        binding: UInt64, windowSession: UInt64): String {
        let frozen = this.sourceSelection
        if (!(actualInstall)) { return "actual_install" }
        if (!(this.windowSession == windowSession)) { return "window" }
        if (!(targetBindingEpoch == binding)) { return "binding" }
        if (!(frozen.documentId.size > 0)) { return "document_valid" }
        if (!(frozen.sessionEpoch > 0)) { return "epoch_valid" }
        if (!(frozen.documentId == selected.documentId)) { return "document" }
        if (!(frozen.sessionEpoch == selected.sessionEpoch)) { return "epoch" }
        if (!(frozen.viewGeneration == selected.viewGeneration)) { return "view_generation" }
        if (!(frozen.version == selected.version)) { return "owner_version" }
        if (!(frozen.revision == selected.revision)) { return "owner_revision" }
        if (!(frozen.anchorByte == selected.anchorByte)) { return "source_anchor" }
        if (!(frozen.focusByte == selected.focusByte)) { return "source_focus" }
        if (!(sourceOwnerVersion == frozen.version)) { return "source_owner_version" }
        if (!(frozen.revision == semantic.selectionRevision)) { return "frozen_selection_revision" }
        if (!(sourceContextEpoch == sourceSemantic.contextEpoch)) { return "source_context" }
        if (!(sourceMirrorRevision == sourceSemantic.mirrorRevision)) { return "source_mirror" }
        if (!(frozen.version == semantic.contentVersion)) { return "frozen_content_version" }
        if (!(semantic.contextEpoch == current.contextEpoch)) { return "context" }
        if (!(semantic.mirrorRevision == current.mirrorRevision)) { return "mirror" }
        if (!(semantic.contentVersion == current.contentVersion)) { return "content_version" }
        if (!(semantic.sourceVersion == current.sourceVersion)) { return "source_version" }
        if (!(semantic.selectionRevision == current.selectionRevision)) { return "selection_revision" }
        return "none"
    }

}

/// Optional synchronous owner notification. It runs after the existing
/// product publication and outside the selection owner's reservation lock.
/// Explicit restoration, AUTO and ordinary selection use the same receipt.
public interface CjguiComposableUiSelectionCompletionProvider {
    func selectionInstallationCompleted(completion: CjguiInstalledSelectionCompletion): Unit
}

/// One bounded observation slot. Pending is not the lifetime of completion.
/// Rechecking current identity expires old observations without replaying any
/// input; a repeated terminal can never notify the same installation twice.
class CjguiSelectionCompletionPublication {
    private var failureObservations: Int64 = 0
    private var held: ?CjguiInstalledSelectionCompletion = None
    private var deliveredWindow: UInt64 = 0u64
    private var deliveredTransfer: UInt64 = 0u64
    private var deliveredProxy: UInt64 = 0u64
    // Current-choice expiry does not erase the native source lease or make a
    // bound editor that already installed a selection eligible for bootstrap.
    private var nativeSourceLease: ?CjguiInstalledSelectionCompletion = None
    private var hasInstalledSelection = false

    static func targetsOwnedSource(completion: CjguiInstalledSelectionCompletion,
        surface: CjguiOwnedTextSurface): Bool {
        return completion.targetNodeId == surface.nodeId && completion.targetResourceId == surface.resourceId &&
            completion.targetNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            surface.nodeKind == completion.targetNodeKind
    }

    func rememberNativeSourceLease(completion: CjguiInstalledSelectionCompletion,
        surface: CjguiOwnedTextSurface): Unit {
        nativeSourceLease = if (CjguiSelectionCompletionPublication.targetsOwnedSource(completion, surface)) {
            Some(completion)
        } else { None }
    }

    func sourceLeaseFor(current: ?CjguiInstalledSelectionCompletion): ?CjguiInstalledSelectionCompletion {
        return if (current.isSome()) { current } else { nativeSourceLease }
    }

    func forgetNativeSourceLease(): Unit { nativeSourceLease = None }

    func recordInstallation(): Unit { hasInstalledSelection = true }
    func installationSeen(): Bool { return hasInstalledSelection }
    func resetInstallation(): Unit { hasInstalledSelection = false }

    func record(completion: CjguiInstalledSelectionCompletion, selected: CjguiSourceSelectionSnapshot,
        semantic: CjguiTextSelectionTicket, binding: UInt64, windowSession: UInt64): Bool {
        if (!completion.matches(selected, semantic, binding, windowSession)) { return false }
        if (deliveredWindow == windowSession && deliveredTransfer == completion.transferId &&
            deliveredProxy == completion.targetProxyGeneration) { return false }
        held = Some(completion)
        deliveredWindow = windowSession; deliveredTransfer = completion.transferId
        deliveredProxy = completion.targetProxyGeneration
        return true
    }

    func current(selected: CjguiSourceSelectionSnapshot, semantic: CjguiTextSelectionTicket,
        binding: UInt64, windowSession: UInt64): ?CjguiInstalledSelectionCompletion {
        if (let Some(completion) <- held) {
            if (completion.matches(selected, semantic, binding, windowSession)) { return Some(completion) }
            if (failureObservations < 16 && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                failureObservations += 1
                getStdOut().writeln("CJGUI_COMPLETION_EXPIRED mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                    "session=${windowSession} transfer=${completion.transferId} proxy=${completion.targetProxyGeneration} " +
                    "reason=${completion.firstMismatch(selected, semantic, binding, windowSession)} " +
                    "old_binding=${completion.targetBindingEpoch} binding=${binding} " +
                    "old_epoch=${completion.sourceSelection.sessionEpoch} epoch=${selected.sessionEpoch} " +
                    "old_view=${completion.sourceSelection.viewGeneration} view=${selected.viewGeneration} " +
                    "old_version=${completion.sourceSelection.version} version=${selected.version} " +
                    "old_revision=${completion.sourceSelection.revision} revision=${selected.revision} " +
                    "old_anchor=${completion.sourceSelection.anchorByte} anchor=${selected.anchorByte} " +
                    "old_focus=${completion.sourceSelection.focusByte} focus=${selected.focusByte} " +
                    "old_context=${completion.semantic.contextEpoch} context=${semantic.contextEpoch} " +
                    "old_mirror=${completion.semantic.mirrorRevision} mirror=${semantic.mirrorRevision} " +
                    "old_content=${completion.semantic.contentVersion} content=${semantic.contentVersion} " +
                    "old_source=${completion.semantic.sourceVersion} source=${semantic.sourceVersion} " +
                    "old_selection=${completion.semantic.selectionRevision} selection=${semantic.selectionRevision}")
                getStdOut().flush()
            }
        }
        held = None
        return None
    }

    func clear(): Unit {
        if (let Some(completion) <- held) {
            if (failureObservations < 16 && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                failureObservations += 1
                getStdOut().writeln("CJGUI_COMPLETION_CLEARED mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                    "session=${completion.windowSession} transfer=${completion.transferId} proxy=${completion.targetProxyGeneration}")
                getStdOut().flush()
            }
        }
        held = None
        deliveredWindow = 0u64; deliveredTransfer = 0u64; deliveredProxy = 0u64
    }

    func installedSelectionCompletion(textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        transfer: CjguiWindowSelectionTransfer): ?CjguiInstalledSelectionCompletion {
        if (!nativeLifetime.isOpen || nativeLifetime.closeStopsNewOwnerWork()) { return None }
        let session = match (textBinding.session) { case Some(value) => value; case None => return None }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value; case None => return None
        }
        let completion = this.current(selected, session.freezeSelectionTicket(),
            textBinding.nativeEpoch, nativeLifetime.sessionToken)
        if (let Some(value) <- completion) {
            if (cjguiAcceptedSelectionTransferId(value.targetNodeId, value.targetResourceId, transfer, textBinding.nativeEpoch) != value.transferId) {
                this.clear()
                return None
            }
        }
        return completion
    }

    // Adopt only a native receipt for the exact owner choice. The binding and
    // renderer are live across the source snapshot and ticket callbacks.
    func adoptInstalledReceipt(requestId: Int64, session: CjguiTextSession,
        context: CjguiSelectionTransferProofContext, textBinding: CjguiWindowTextBinding,
        lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome): ?CjguiInstalledSelectionCompletion {
        if (!context.active) { return None }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value; case None => return None
        }
        let semantic = session.freezeSelectionTicket()
        let completed = CjguiInstalledSelectionCompletion(requestId, lifetime.sessionToken, selected, semantic,
            context.candidate, context.receipt, context.sourceBody, context.currentTargetBody,
            sourceSemantic: context.sourceSemantic)
        if (!this.record(completed, selected, semantic,
            textBinding.nativeEpoch, lifetime.sessionToken)) { return None }
        outcome.recordStatus(internalRendererPublishInstalledSelectionOwner(completed))
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
            outcome.recordFailure("installed_owner_publication:${outcome.status}")
            return None
        }
        this.rememberNativeSourceLease(completed, textBinding.surface)
        return Some(completed)
    }

    func confirmInstalledSource(completed: CjguiInstalledSelectionCompletion, session: CjguiTextSession,
        textBinding: CjguiWindowTextBinding, scenes: CjguiWindowScenePublication, scroll: CjguiWindowScrollState,
        outcome: CjguiWindowNativeOutcome): Bool {
        cjguiRecordInstalledScrollOriginSource(scenes.input, scroll, session, completed.targetNodeId,
            textBinding.sourceEpoch)
        this.recordInstallation()
        if (CjguiSelectionCompletionPublication.targetsOwnedSource(completed, textBinding.surface) &&
            session.needsNativeSelectionRestore()) {
            let mirror = session.mirrorSnapshot()
            let version = completed.sourceSelection.version
            if (mirror.prepared && mirror.contentVersion == version && mirror.sourceVersion == version &&
                mirror.contextEpoch == completed.sourceContextEpoch && mirror.text == completed.targetBody &&
                !session.confirmNativeSelectionRestored(version, completed.targetSelectionStart16,
                    completed.targetSelectionEnd16)) {
                outcome.recordFailure("installed_source_selection_confirmation_failed")
                return false
            }
        }
        return true
    }

    func completeInstalledPointerDispatch(completed: CjguiInstalledSelectionCompletion,
        origin: ?CjguiMacTextPointerSelectionDispatch, pointerInput: CjguiWindowPointerInput,
        lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome): Unit {
        if (let Some(original) <- origin) {
            if (original.nativeIdentity != 0u64) {
                let pointerStatus = internalRendererCompletePointerSelectionDispatch(original.nativeIdentity,
                    completed, if (original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) { 1u8 } else { 0u8 })
                if (pointerStatus == CJGUI_INTERNAL_RENDERER_OK) {
                    pointerInput.completeDispatch(original.nativeIdentity)
                } else {
                    outcome.recordFailure("pointer_completion:${pointerStatus}")
                    let _ = internalRendererRefusePointerSelectionDispatch(lifetime.sessionToken, original.nativeIdentity)
                }
            }
        }
    }

    func isCurrentCompletion(value: CjguiInstalledSelectionCompletion, textBinding: CjguiWindowTextBinding,
        lifetime: CjguiWindowNativeLifetime, textSelectionTransfer: CjguiWindowSelectionTransfer): Bool {
        return cjguiCandidateSelectionCompletionStillCurrent(value,
            this.installedSelectionCompletion(textBinding, lifetime, textSelectionTransfer))
    }
}

/// Records the accepted native receipt and notifies the current source owner
/// after the caller has published the choice. The publication holds the proof.
class CjguiWindowSelectionReceipts {
    func currentInstallation(): ?CjguiInstalledSelectionCompletion {
        return selectionCompletionPublication.installedSelectionCompletion(textBinding, nativeLifetime, textSelectionTransfer)
    }

    func acceptedTransferId(nodeId: Int64, resourceId: Int64): UInt64 {
        return cjguiAcceptedSelectionTransferId(nodeId, resourceId, textSelectionTransfer,
            textBinding.nativeEpoch)
    }

    func currentSourceLease(): ?CjguiInstalledSelectionCompletion {
        return selectionCompletionPublication.sourceLeaseFor(currentInstallation())
    }

    private let selectionCompletionPublication: CjguiSelectionCompletionPublication
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let textBinding: CjguiWindowTextBinding
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication
    private let pointerInput: CjguiWindowPointerInput
    private let scrollState: CjguiWindowScrollState
    private let controller: CjguiComposableUiController
    private let candidateObserver: CjguiWindowCandidateObserver
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let detachedSourceReading: CjguiWindowDetachedSourceReading
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let displayEffects: CjguiWindowDisplayProgressState
    private let selectionPaintState: CjguiWindowSelectionPaintState
    private let candidateSelectionState: CjguiWindowCandidateSelectionState
    private let frameObservation: CjguiWindowFrameObservation
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let commandState: CjguiWindowCommandState
    private let textPositions: CjguiWindowTextPositions
    private let focusPublication: CjguiWindowFocusPublication
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let caretInput: CjguiWindowCaretInput

    init(selectionCompletionPublication: CjguiSelectionCompletionPublication, textSelectionTransfer: CjguiWindowSelectionTransfer,
        textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, scenes: CjguiWindowScenePublication,
        pointerInput: CjguiWindowPointerInput, scrollState: CjguiWindowScrollState,
        controller: CjguiComposableUiController, candidateObserver: CjguiWindowCandidateObserver,
        detachedSourceReading: CjguiWindowDetachedSourceReading, selectionRestoration: CjguiWindowSelectionRestoreLifecycle,
        projectionRefresh: CjguiWindowProjectionRefresh, displayEffects: CjguiWindowDisplayProgressState,
        selectionPaintState: CjguiWindowSelectionPaintState,
        candidateSelectionState: CjguiWindowCandidateSelectionState, frameObservation: CjguiWindowFrameObservation,
        inputLinkTrace: CjguiWindowInputLinkTracer, commandState: CjguiWindowCommandState,
        textPositions: CjguiWindowTextPositions, focusPublication: CjguiWindowFocusPublication,
        ownerHandoff: CjguiWindowOwnerHandoff,
        caretInput: CjguiWindowCaretInput) {
        this.selectionCompletionPublication = selectionCompletionPublication
        this.textSelectionTransfer = textSelectionTransfer
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
        this.pointerInput = pointerInput
        this.scrollState = scrollState
        this.controller = controller
        this.candidateObserver = candidateObserver
        this.selectionRestoration = selectionRestoration
        this.detachedSourceReading = detachedSourceReading
        this.projectionRefresh = projectionRefresh
        this.displayEffects = displayEffects
        this.selectionPaintState = selectionPaintState
        this.candidateSelectionState = candidateSelectionState
        this.frameObservation = frameObservation
        this.inputLinkTrace = inputLinkTrace
        this.commandState = commandState
        this.textPositions = textPositions
        this.focusPublication = focusPublication
        this.ownerHandoff = ownerHandoff
        this.caretInput = caretInput
    }

    func acceptSceneChoice(residentSource: ?CjguiResidentInstalledSelectionSource,
        selectionTransfer: ?CjguiCandidateSelectionTransfer, candidateSelection: ?CjguiCandidateSelectionDeclaration,
        focusRegistration: CjguiWindowFocusRegistration, modalReturns: CjguiWindowModalReturn):
        (?CjguiInstalledSelectionCompletion, Bool) {
        caretInput.publishResidentTextSource(residentSource)
        let (successor, authorFocusSuperseded) = this.adoptCandidateSelectionCompletion(selectionTransfer, focusRegistration, modalReturns)
        candidateSelectionState.publish(candidateSelection, focusSuperseded: authorFocusSuperseded)
        return (successor, authorFocusSuperseded)
    }

    /// The participant has committed this accepted scene. Complete its original selection handoff
    /// before the next input can observe the new command bindings.
    func publishAfterParticipant(candidateCommands: ArrayList<CjguiComposableUiCommand>,
        selectionTransfer: ?CjguiCandidateSelectionTransfer, successor: ?CjguiInstalledSelectionCompletion,
        selectionSubmission: CjguiWindowSelectionSubmission): Unit {
        commandState.replaceCommandBindings(candidateCommands)
        // Participant mapping and accepted binding belong to this same B.
        // Complete with its original request, before the next input dequeue.
        this.completeAcceptedOwnerHandoff(selectionTransfer, successor)
        selectionSubmission.adoptCandidatePointerContinuation(selectionTransfer, successor)
        this.notifyInstalledSelectionCompletion(successor)
        this.restageAcceptedPreviewSelectionDecoration()
    }

    func adoptCandidateSelectionCompletion(transfer: ?CjguiCandidateSelectionTransfer,
        focusRegistration: CjguiWindowFocusRegistration, modalReturns: CjguiWindowModalReturn):
        (?CjguiInstalledSelectionCompletion, Bool) {
        let value = match (transfer) { case Some(result) => result; case None => return (None, false) }
        let result = internalRendererCandidateSelectionReceipt(nativeLifetime.sessionToken, UInt64(scenes.input.version),
            value.context.candidate.transferId)
        if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
            throw Exception("candidate_installation_receipt_unavailable:${result.status}")
        }
        value.context.activate(result.receipt)
        textSelectionTransfer.adoptActivated(value.context)
        let presentation = if (value.projection.targetNodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            CjguiPresentationTextSurface(value.projection.targetNodeId, value.projection.targetResourceId,
                scenes.input.version)
        } else { CjguiPresentationTextSurface.absent() }
        focusRegistration.adoptSelectionBinding(result.receipt.bindingEpoch, presentation,
            value.context.candidate.sourceRendererSessionGeneration)
        let target = scenes.input.nodeForId(value.projection.targetNodeId)
        focusPublication.recordCandidateInstalledSelection(target, Int64(result.receipt.selectionStart16),
            Int64(result.receipt.selectionEnd16))
        selectionPaintState.retire()
        let session = textBinding.session.getOrThrow()
        let completed = this.recordInstalledSelectionCompletion(-1, session)
        let authorFocusSuperseded = completed.isNone() &&
            nativeOutcome.status == CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED
        if (authorFocusSuperseded) {
            // The original body edit and this scene are already committed.
            // The original FOCUS event will publish the author's actual choice.
            selectionCompletionPublication.clear()
            selectionCompletionPublication.forgetNativeSourceLease()
            textSelectionTransfer.invalidateActive()
            caretInput.retireResidentTextSource()
            focusPublication.clearProjectedFocus()
            if (let Some(owner) <- ownerHandoff.current()) {
                if (value.ownerHandoffIdentity == owner.identity) {
                    ownerHandoff.retire("human_selection_superseded")
                }
            }
            if (modalReturns.traceEnabled()) {
                selectionRestoration.traceModalReturn("owner_installation_superseded",
                    "transfer=${value.context.candidate.transferId} scene=${scenes.input.version}")
            }
            nativeOutcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
        } else {
            if (completed.isNone()) {
                if (modalReturns.traceEnabled()) {
                    selectionRestoration.traceModalReturn("owner_installation_refused",
                        "node=${target.nodeId} transfer=${value.context.candidate.transferId} binding=${textBinding.nativeEpoch} " +
                        "status=${nativeOutcome.status} reason=${nativeOutcome.failure}")
                }
                throw Exception("candidate_installation_identity_changed")
            }
            selectionPaintState.publishTransfer(selectionPaintPublicationForAcceptedPreview(completed.getOrThrow(),
                internalRendererSupportsStagedPreviewSelectionPaint()))
        }
        let cleanup = internalRendererDiscardSelectionTransferCapsule(nativeLifetime.sessionToken, value.context.candidate.transferId)
        if (cleanup == CJGUI_INTERNAL_RENDERER_OK) {
            let _ = internalRendererReleaseSelectionTransfer(nativeLifetime.sessionToken, value.context.candidate.transferId)
        } else { textSelectionTransfer.deferRetirement(value.context.candidate.transferId) }
        return (completed, authorFocusSuperseded)
    }

    func recordInstalledSelectionCompletion(requestId: Int64, session: CjguiTextSession):
        ?CjguiInstalledSelectionCompletion {
        let context = match (textSelectionTransfer.active()) {
            case Some(value) => value; case None => return None
        }
        let receipt = selectionCompletionPublication.adoptInstalledReceipt(requestId, session, context,
            textBinding, nativeLifetime, nativeOutcome)
        let completed = match (receipt) { case Some(value) => value; case None => return None }
        let selected = completed.sourceSelection
        candidateObserver.recordSelectionInstallation(completed, selected)
        if (!selectionCompletionPublication.confirmInstalledSource(completed, session,
            textBinding, scenes, scrollState, nativeOutcome)) { return None }
        candidateObserver.traceSelectionInstallation(completed, selected)
        selectionCompletionPublication.completeInstalledPointerDispatch(completed, context.pointerDispatch,
            pointerInput, nativeLifetime, nativeOutcome)
        pointerInput.rememberMacTextPointerSelection(context.pointerDispatch, completed)
        return receipt
    }

    func completeAcceptedOwnerHandoff(selectionTransfer: ?CjguiCandidateSelectionTransfer,
        successor: ?CjguiInstalledSelectionCompletion): Unit {
        if (let Some(transfer) <- selectionTransfer) {
            if (let Some(completed) <- successor) {
                if (ownerHandoff.current().isSome() && transfer.ownerHandoffIdentity == ownerHandoff.current()
                    .getOrThrow()
                    .identity) {
                    if (caretInput.editApplied() && caretInput.prefix().isSome() &&
                        (caretInput.prefix().getOrThrow().eventKind == 35u32 ||
                         caretInput.prefix().getOrThrow().eventKind == 34u32) &&
                        caretInput.handoffIdentity() == transfer.ownerHandoffIdentity) {
                        caretInput.retainCompletionTransfer(completed.transferId)
                    }
                    ownerHandoff.complete(completed, transfer.projection.semantic)
                    let _ = caretInput.retryCandidateCompletion(ownerHandoff)
                }
            }
        }
    }

    func notifyInstalledSelectionCompletion(completed: ?CjguiInstalledSelectionCompletion): Unit {
        let value = match (completed) { case Some(result) => result; case None => return }
        // The existing product publication can change the choice. Revalidate
        // before notifying, so a late completion cannot overwrite that authority.
        let current = selectionCompletionPublication.installedSelectionCompletion(textBinding, nativeLifetime, textSelectionTransfer)
        if (current.isNone() || current.getOrThrow().transferId != value.transferId ||
            current.getOrThrow().targetProxyGeneration != value.targetProxyGeneration) { return }
        if (let Some(reading) <- detachedSourceReading.current()) {
            if (reading.transfer != value.transferId) { detachedSourceReading.clear() }
        }
        if (let Some(provider) <- (controller as CjguiComposableUiSelectionCompletionProvider)) {
            provider.selectionInstallationCompleted(value)
        }
        selectionRestoration.completePointerPresentationRestoreIfCurrent(value)
    }

    private func selectionCompletionStillCurrent(value: CjguiInstalledSelectionCompletion): Bool {
        return selectionCompletionPublication.isCurrentCompletion(value, textBinding, nativeLifetime, textSelectionTransfer)
    }

    func recordOrdinaryRestorePaint(instanceToken: Int64, request: CjguiPendingSelectionRestore,
        session: CjguiTextSession, native: ?CjguiSelectionPaintNativeRestore,
        ownerSelection: ?CjguiSourceSelectionSnapshot): Unit {
        if (!selectionPaintState.freezeOrdinaryRestore(nativeLifetime, scenes, textBinding, instanceToken,
            request, session, native, ownerSelection) &&
            internalRendererSupportsStagedPreviewSelectionPaint() && request.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            selectionPaintState.invalidateOrdinaryRestore(nativeLifetime)
        }
    }

    private func stageCommittedSelectionPaint(value: CjguiInstalledSelectionCompletion,
        ticket: CjguiAcceptedSelectionTicket, session: CjguiTextSession, proxyOnlyPaint: Bool): Unit {
        if (!this.selectionCompletionStillCurrent(value)) {
            return
        }
        let result = internalRendererFinishSelectionPaint(value,
            proxyOnlyPaint || ticket.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        if (!this.selectionCompletionStillCurrent(value)) {
            return
        }
        if (result[0] == CJGUI_INTERNAL_RENDERER_OK) {
            let decorated = selectionPaintState.publishAcceptedDecoration(nativeLifetime, scenes, textBinding,
                textSelectionTransfer, selectionCompletionPublication, candidateSelectionState, controller, inputLinkTrace, value)
            if (!this.selectionCompletionStillCurrent(value)) {
                return
            }
            if (decorated) {
                if (let Some(origin) <- pointerInput.selectionDispatch()) {
                    if (origin.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) {
                        pointerInput.selectionPaintHandled()
                    }
                }
                selectionPaintState.publishTransfer(
                    selectionPaintPublicationForAcceptedPreview(value,
                        internalRendererSupportsStagedPreviewSelectionPaint()))
            } else {
                selectionPaintState.publishTransfer(
                    if (result[1] || internalRendererSupportsStagedPreviewSelectionPaint()) { Some(value) } else { None })
                var refreshForCommit = result[1]
                if (!result[1] && !internalRendererSupportsProxySelectionPaint()) {
                    // Text preview selections are mapped by the application from
                    // the accepted source owner across every accepted display
                    // fragment. The framework validates those bodies against its
                    // accepted scene before staging one atomic numeric batch.
                    var stagedPaint = Int32(-1)
                    if (ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
                        if (let Some(provider) <- (controller as CjguiComposableUiSelectionDecorationProvider)) {
                            if (let Some(decoration) <- provider.acceptedSelectionDecoration(value)) {
                                if (!this.selectionCompletionStillCurrent(value)) {
                                    return
                                }
                                let scene = frameObservation.windowProjection().acceptedSceneVersion
                                if (let Some(selected) <- session.sourceSelectionSnapshot()) {
                                    stagedPaint = internalRendererStagePreviewSelectionDecorationForCurrentOwner(
                                        nativeLifetime.sessionToken, value, selected, decoration, scene, cjguiAcceptedSceneNodes(nativeLifetime.isOpen, scenes.rendered))
                                }
                            }
                        }
                    }
                    refreshForCommit = stagedPaint != CJGUI_INTERNAL_RENDERER_OK
                }
                if (refreshForCommit) {
                    projectionRefresh.request()
                }
            }
        } else {
            selectionPaintState.publishTransfer(Some(value))
            nativeOutcome.recordFailure("selection_paint_publication:${result[0]}")
            selectionPaintState.traceSelectionDecoration(nativeLifetime, scenes, inputLinkTrace, value, "native_finish", result[0])
            projectionRefresh.request()
        }
    }

    func publishExplicitSelection(ticket: CjguiAcceptedSelectionTicket, proxyStart16: Int64,
        proxyEnd16: Int64, restoreRequestId: Int64, session: CjguiTextSession,
        candidate: ?CjguiAcceptedTextPosition, publish: () -> Unit, proxyOnlyPaint: Bool): Unit {
        // The receipt includes actual native focus. Publish that same
        // target to the window before the next scene: a restore may
        // have started from a toolbar button, whose old focus would
        // otherwise clear the just-installed source caret on refresh.
        focusPublication.recordExplicitSelection(ticket.nodeId, proxyStart16, proxyEnd16)
        textPositions.commit(ticket.nodeId, candidate)
        // Capture the actual installed receipt and adopted owner choice
        // while they still belong to this commit. Pending lifetime is
        // unrelated: AUTO may clear it before the consumer's next turn.
        let completed = this.recordInstalledSelectionCompletion(restoreRequestId, session)
        let canPaintAcceptedText = ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            internalRendererSupportsProxySelectionPaint()
        if (canPaintAcceptedText) {
            if (let Some(value) <- completed) {
                // This paint uses the already adopted source and the
                // current layout. Give it a frame opportunity while
                // the new command declarations are being republished.
                this.stageCommittedSelectionPaint(value, ticket, session, proxyOnlyPaint)
            }
        }
        let commandDeclarationsReady = match (completed) {
            case Some(value) => commandState.republishInstalledSelectionCommands(value, selectionCompletionPublication, textSelectionTransfer, projectionRefresh)
            case None => false
        }
        publish()
        this.notifyInstalledSelectionCompletion(completed)
        if (let Some(value) <- completed) {
            selectionRestoration.finishInlineDismissalReturnFromReceipt(value, commandDeclarationsReady)
        }
        // Only this actual common terminal publishes paint. Pending
        // lifetime and later mirror/scene readback are irrelevant.
        if (let Some(value) <- completed) {
            if (!canPaintAcceptedText) {
                this.stageCommittedSelectionPaint(value, ticket, session, proxyOnlyPaint)
            }
            // Complete owner handoff after commands and callbacks as
            // before. The painted choice does not settle input.
            if (this.selectionCompletionStillCurrent(value)) {
                ownerHandoff.complete(value, ticket.semantic)
            }
        } else { projectionRefresh.request() }
        if (caretInput.isDispatching() || caretInput.editApplied()) {
            let _ = caretInput.finish(1u32, ownerHandoff)
        }
    }

    @When[os == "Windows"]
    func restageAcceptedPreviewSelectionDecoration(): Unit {
        let publication = match (selectionPaintState.current()) { case Some(value) => value; case None => return }
        match (publication) {
            case CjguiPreviewSelectionPaintPublication.Restore(basis, clearPending) =>
                selectionPaintState.restageOrdinaryRestore(nativeLifetime, scenes, textBinding, textSelectionTransfer,
                    controller, displayEffects, nativeOutcome, basis, clearPending)
            case _ => selectionPaintState.restageTransferredPreviewPaint(nativeLifetime, scenes, textBinding,
                controller, displayEffects, publication)
        }
    }

    @When[os != "Windows"]
    func restageAcceptedPreviewSelectionDecoration(): Unit {}
}
