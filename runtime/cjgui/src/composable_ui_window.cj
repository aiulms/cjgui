package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*
import std.overflow.*
import std.time.*

@When[os == "Windows"]
func cjguiFinishWindowSelectionGesture(input: CjguiWindowSelectionInput, event: InternalRendererPumpResult,
    acceptedSourceChoice: Bool): Unit {
    input.finishWindowsSelectionGestureDecision(event, acceptedSourceChoice)
}

@When[os != "Windows"]
func cjguiFinishWindowSelectionGesture(_: CjguiWindowSelectionInput, event: InternalRendererPumpResult,
    acceptedSourceChoice: Bool): Unit {}

public class CjguiComposableUiWindow <: CjguiSharedOperationWindowProjectionProvider &
    CjguiSharedOperationWindowProgressProvider & CjguiSharedOperationTransferReceiptProvider &
    CjguiSharedOperationPositionMotionProvider & CjguiSharedOperationUiStructureProvider &
    CjguiWindowInputActions & CjguiWindowGeometryVersions &
    CjguiWindowRefreshDriver {
    private let controller: CjguiComposableUiController
    private let candidateBasis: CjguiWindowCandidateBasis
    private let projectionDeclaration: CjguiWindowProjectionDeclaration
    private let candidateObserver: CjguiWindowCandidateObserver
    private let candidateConfiguration: CjguiWindowCandidateConfiguration
    private let semanticEligibility: CjguiWindowSemanticEligibility
    private let projectionFailure: CjguiWindowProjectionFailure
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let wheelPreparation: CjguiWindowWheelPreparation
    private let preparedScheduling: CjguiWindowPreparedScheduling
    private let modalFocus: CjguiWindowModalFocus
    private let textOwnerOperations: CjguiWindowTextOwnerOperations
    private let capturedRangeInput: CjguiWindowCapturedRangeInput
    private let selectionReceipts: CjguiWindowSelectionReceipts
    private let selectionInstallation: CjguiWindowSelectionInstallation
    private let acceptedInput: CjguiWindowAcceptedInput
    private let geometryReader: CjguiWindowSelectionGeometryReader
    private let geometryQueries: CjguiWindowTextGeometryQueries
    private let pointerAccess: CjguiWindowPointerContext
    private let textSessionLifecycle: CjguiWindowTextSessionLifecycle
    private let plainNavigation: CjguiWindowPlainNavigation
    private let selectionSubmission: CjguiWindowSelectionSubmission
    private let selectionInput: CjguiWindowSelectionInput
    private let inputReceipts: CjguiWindowInputReceipts
    private let keyInput: CjguiWindowKeyInput
    private let nodeInput: CjguiWindowNodeInput
    private let inputDrain: CjguiWindowInputDrain
    private let nativeEvents: CjguiWindowNativeEventDispatch
    // A mutable viewport, split or tab page belongs to one window instance.
    private let instanceToken: Int64 = CjguiWindowNativeLifetime.allocateInstance()
    private let layoutScenePreparation: CjguiWindowLayoutScenePreparation
    private let layoutCandidateInputs: CjguiWindowLayoutCandidateInputs
    private let sceneBatchPreparation: CjguiWindowSceneBatchPreparation
    private let startupSequence: CjguiWindowStartupSequence
    private let sessionRetirement: CjguiWindowSessionRetirement
    private let semanticPublication: CjguiWindowSemanticPublication
    private let acceptedFocusRestoration: CjguiWindowAcceptedFocusRestoration
    private let semanticPresentation: CjguiWindowSemanticPresentation
    private let nativeCandidateConstruction: CjguiWindowNativeCandidateConstruction
    private let nativeSurface: CjguiWindowNativeSurface
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let focusPublication: CjguiWindowFocusPublication
    private let framePublication: CjguiWindowFramePublication
    private let frameObservation: CjguiWindowFrameObservation
    private let focusRegistration: CjguiWindowFocusRegistration
    private let focusNavigation: CjguiWindowFocusNavigation
    private let inputFeedback: CjguiWindowInputFeedback
    private prop sessionToken: UInt64 { get() { return nativeLifetime.sessionToken } }
    private prop isWindowOpen: Bool { get() { return nativeLifetime.isOpen } }
    private let fileChoice = CjguiComposableUiFileChoice()
    // Native accepted explicit edit-delta delivery for this window.
    private prop textRangeEditDeltaDeliveryEnabled: Bool {
        get() { return textBinding.rangeDeltaDeliveryEnabled }
    }
    // A refused local edit needs proxy recovery after the FIFO drain.
    private let proxyRecovery = CjguiWindowProxyRecovery()
    private let proxyRestoration: CjguiWindowProxyRestoration
    private let textBinding = CjguiWindowTextBinding()
    private let activationPrefixGate = CjguiMacActivationPrefixGate()
    private let detachedSourceReading: CjguiWindowDetachedSourceReading
    private let composition = CjguiWindowComposition()
    private let presentationSurface: CjguiWindowPresentationSurface
    private let compositionDelivery: CjguiWindowCompositionDelivery
    private let ownerTurns: CjguiWindowOwnerTurns
    private let eventSchedule: CjguiWindowEventSchedule
    private let closeRequests: CjguiWindowCloseRequests
    private let exitReadiness: CjguiWindowExitReadiness
    private prop ownerTurnBudget: ?CjguiOwnerTurnBudget { get() { return ownerTurns.budget } }
    private let preparation = CjguiWindowPreparationState()
    // The first rejection freezes the bounded diagnostic history.
    private let candidateFailureTrace = CjguiWindowCandidateFailureTrace(
        enabled: getVariable("CJGUI_CANDIDATE_FIRST_FAILURE").isSome())
    private let selectionRestoreTrace = CjguiWindowSelectionRestoreTrace(
        getVariable("CJGUI_SOURCE_SCENE_STALE_TRACE").isSome())
    private let layoutSliceTrace = CjguiWindowLayoutSliceTrace(
        getVariable("CJGUI_LAYOUT_SLICE_TRACE") == Some("1"))
    private let preparationCorrelation = CjguiWindowPreparationCorrelation(
        enabled: getVariable("CJGUI_PREPARATION_CORRELATION").isSome(),
        endSemantic: getVariable("CJGUI_PREPARATION_CORRELATION_END_SEMANTIC_PREFIX") ?? "",
        selection: getVariable("CJGUI_PREPARATION_CORRELATION_FIRST_DRAG_SELECTION") == Some("1"))
    private let textSessionCounters = CjguiWindowTextSessionCounters()
    private let nativeOutcome = CjguiWindowNativeOutcome()
    private mut prop lastNativeStatus: Int32 {
        get() { return nativeOutcome.status }
        set(value) { nativeOutcome.recordStatus(value) }
    }
    private let scenes: CjguiWindowScenePublication
    private let acceptedSemanticBindings = CjguiWindowSemanticBindings()
    // The last accepted background and the current candidate have separate lifetimes.
    private let windowBackground = CjguiWindowBackgroundState()
    private let projectionRevisions = CjguiWindowProjectionRevisions()
    private let refreshState = CjguiWindowRefreshState()
    // At most one native ticket owns a pending candidate and its consumed refresh epoch.
    private let presentSettlement: CjguiWindowPresentSettlement
    // A pending native ticket defers the requested close.
    private prop closeIntentPending: Bool { get() { return nativeLifetime.hasCloseIntent } }
    private let startup = CjguiWindowStartupProgress()
    private prop discardRetryReason: String { get() { return nativeLifetime.discardReason } }
    private mut prop lastNativeFailure: String {
        get() { return nativeOutcome.failure }
        set(value) { nativeOutcome.recordFailure(value) }
    }
    private mut prop startupPhase: String {
        get() { return startup.phase }
        set(value) { startup.recordPhase(value) }
    }
    private prop windowSessionIdentity: String { get() { return nativeLifetime.windowIdentity } }
    private let displayEffects = CjguiWindowDisplayProgressState()
    private let diagnostics = CjguiWindowDiagnostics()
    private let passMetrics = CjguiWindowPassMetrics()
    private let projectedFocus: CjguiWindowFocusState
    private let readingLayoutFocus = CjguiWindowReadingLayoutFocus()
    // A capture identifies one original target in the current native session.
    private let pointerCapture = CjguiWindowPointerCapture()
    private let pointerInput: CjguiWindowPointerInput
    private let focusRequests = CjguiWindowFocusRequests()
    private let pageFocus = CjguiWindowPageFocus()
    private let hoverState: CjguiWindowHoverState
    private let pressState = CjguiWindowPressState()
    private let pressMotion: CjguiWindowPressMotionState
    private let layerFocus = CjguiWindowLayerFocus()
    private let modalReturns = CjguiWindowModalReturn()
    private let inputLinkTrace = CjguiWindowInputLinkTracer()
    // Bounded diagnostics for accepted focus, scroll and viewport transitions.
    private let focusScrollTrace = CjguiWindowFocusScrollTracer()
    // An open menu retains the original request’s target and selection.
    private let contextMenu: CjguiWindowContextMenu
    private let commandState: CjguiWindowCommandState
    private let transferLedger = CjguiComposableUiTransferLedger()
    private let dataTransferState = CjguiWindowDataTransferState()
    // Reuse the renderer measurer for the lifetime of its native session.
    private let textMeasurerState: CjguiWindowTextMeasurerState
    private prop textMeasurer: CjguiInternalRendererTextMeasurer { get() { return textMeasurerState.current } }
    private let layoutSliceWork: CjguiWindowLayoutSliceWork
    private let staticLayoutAdvance: CjguiWindowStaticLayoutAdvance
    private let staticCandidateBuilder: CjguiWindowStaticCandidateBuilder
    private let nativePreparation: CjguiWindowNativePreparationFlow
    private let layoutPreparation = CjguiWindowLayoutPreparation()
    private let viewState: CjguiWindowViewState
    private let scrollOrigin: CjguiWindowScrollOriginRebase
    private let scrollState = CjguiWindowScrollState()
    // Scoped IDs follow the candidate commit and rollback boundary.
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let interactionPaint = CjguiWindowInteractionPaint()
    // Per-window first-frame presentation custody. It only defers redundant
    // follow-up interaction/animation paint submissions.
    private let firstFramePresentationGate = CjguiWindowFirstFramePresentationGate()
    private let motionClock: CjguiWindowAnimationClock
    private let motionCoordinator: CjguiWindowMotionCoordinator
    private let closeLifecycleTrace = CjguiCloseLifecycleTrace(
        enabled: getVariable("CJGUI_CLOSE_LIFECYCLE_TRACE") == Some("1"))
    private let interactionStage: CjguiWindowInteractionStage
    private let platformAppearance = CjguiWindowPlatformAppearance()
    /// Content version of the accepted full projection used to validate text-geometry queries.
    public var geometryContentVersion: Int64 = 1
    /// Layout version used by accepted geometry requests.
    public var geometryLayoutVersion: Int64 = 1
    /// Transform revision used to detect geometry changes during a query.
    public var geometryTransformVersion: Int64 = 1
    private let sceneNodeWriter: CjguiWindowSceneNodeWriter
    private let preparationHandoffTraceEnabled: Bool = getVariable("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL") == Some("1")
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let installedSource = CjguiWindowInstalledSource()
    private let localText = CjguiWindowLocalTextState()
    private let caretInput: CjguiWindowCaretInput
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let textSelectionTransfer = CjguiWindowSelectionTransfer()
    private let textPositions = CjguiWindowTextPositions()
    private let selectionGeometry = CjguiWindowSelectionGeometryState()
    private let selectionRestore = CjguiWindowSelectionRestoreState()
    private let selectionCompletionPublication = CjguiSelectionCompletionPublication()
    private let selectionPaintState = CjguiWindowSelectionPaintState()
    private let candidateSelectionState = CjguiWindowCandidateSelectionState()
    private let initialTextFocus = CjguiWindowInitialTextFocus()

    /// Connect the controller, renderer session and per-window owners in dependency order.
    public init(
        controller: CjguiComposableUiController,
        configuration!: CjguiMacosApplicationWindowConfiguration = CjguiMacosApplicationWindowConfiguration.standard()
    ) {
        this.controller = controller
        this.viewState = CjguiWindowViewState(instanceToken)
        this.nativeLifetime = CjguiWindowNativeLifetime()
        this.presentSettlement = CjguiWindowPresentSettlement(nativeOutcome, refreshState, startup, displayEffects)
        this.nativeSurface = CjguiWindowNativeSurface(configuration, nativeLifetime, nativeOutcome, textBinding, startup)
        this.scenes = CjguiWindowScenePublication()
        this.pointerInput = CjguiWindowPointerInput(nativeLifetime, pointerCapture, layerFocus, textBinding,
            controller, scenes)
        this.displayEffects.reset()
        this.passMetrics.reset()
        this.projectedFocus = CjguiWindowFocusState()
        this.hoverState = CjguiWindowHoverState()
        this.textMeasurerState = CjguiWindowTextMeasurerState()
        this.identityRegistry = CjguiComposableUiIdentityRegistry()
        let animationEpoch = MonoTime.now()
        this.animationDriver = CjguiComposableUiAnimationDriver(instanceToken)
        this.pressMotion = CjguiWindowPressMotionState(animationDriver)
        this.motionClock = CjguiWindowAnimationClock(animationEpoch, nativeLifetime, animationDriver, interactionPaint)
        this.candidateBasis = CjguiWindowCandidateBasis(controller, instanceToken, nativeLifetime, scenes,
            textBinding, refreshState, projectedFocus, viewState, animationDriver, interactionPaint, scrollState)
        this.detachedSourceReading = CjguiWindowDetachedSourceReading(nativeLifetime, scenes, textBinding,
            layerFocus, selectionCompletionPublication, textSelectionTransfer)
        this.caretInput = CjguiWindowCaretInput(nativeLifetime, instanceToken, textBinding, textSelectionTransfer,
            nativeOutcome, scenes, selectionCompletionPublication, projectedFocus)
        this.ownerHandoff = CjguiWindowOwnerHandoff(nativeLifetime, instanceToken, textBinding, textSelectionTransfer,
            nativeOutcome, caretInput, selectionRestore, selectionCompletionPublication, detachedSourceReading)
        this.commandState = CjguiWindowCommandState(controller, nativeLifetime, scenes, projectedFocus,
            projectionRevisions, identityRegistry, textBinding, ownerHandoff, nativeOutcome)
        this.contextMenu = CjguiWindowContextMenu(controller, nativeLifetime, scenes, projectedFocus,
            textBinding, commandState, identityRegistry, nativeOutcome)
        this.ownerTurns = CjguiWindowOwnerTurns(nativeLifetime, layoutSliceTrace, layoutPreparation,
            candidateBasis, preparationCorrelation)
        this.eventSchedule = CjguiWindowEventSchedule(nativeLifetime, ownerTurns, animationDriver,
            scrollState, preparation, layoutPreparation, presentSettlement, refreshState, focusRequests,
            activationPrefixGate, nativeOutcome, scenes)
        let motionCoordinator = CjguiWindowMotionCoordinator(nativeLifetime, scenes, identityRegistry,
            projectionRevisions, presentSettlement, displayEffects, interactionPaint, animationDriver,
            eventSchedule, motionClock)
        this.motionCoordinator = motionCoordinator
        // The stop is the same validated channel stop the public translation
        // API exposes. It never authorizes activation; the press lease does.
        this.pressMotion.bindStopPositionHandler({ key, atTime =>
            motionCoordinator.stopNodeTranslation(key, atTime).applied })
        this.pressState.bindPressMotion(this.pressMotion)
        this.projectionDeclaration = CjguiWindowProjectionDeclaration(controller, startup, ownerTurns,
            selectionPaintState, diagnostics, passMetrics, identityRegistry)
        this.focusPublication = CjguiWindowFocusPublication(controller, displayEffects, identityRegistry,
            layerFocus, modalReturns, nativeLifetime, pageFocus, projectedFocus, scenes, textBinding)
        this.framePublication = CjguiWindowFramePublication(displayEffects, passMetrics, projectionRevisions,
            refreshState, windowBackground, platformAppearance, inputLinkTrace, nativeLifetime, identityRegistry,
            nativeOutcome, scenes)
        this.frameObservation = CjguiWindowFrameObservation(nativeLifetime, scenes, displayEffects,
            passMetrics, projectedFocus, focusPublication, refreshState, nativeOutcome, startup, layerFocus,
            windowBackground, diagnostics)
        this.closeRequests = CjguiWindowCloseRequests(controller, nativeLifetime, nativeOutcome,
            refreshState, closeLifecycleTrace)
        this.exitReadiness = CjguiWindowExitReadiness(nativeLifetime, eventSchedule, textSelectionTransfer,
            caretInput, selectionRestore, modalReturns, activationPrefixGate, textBinding, presentSettlement,
            preparation, layoutPreparation)
        this.sceneNodeWriter = CjguiWindowSceneNodeWriter(nativeLifetime, instanceToken, scenes,
            projectedFocus, projectionRevisions, localText, controller, textBinding, proxyRecovery,
            acceptedSemanticBindings, composition, nativeOutcome)
        this.focusRegistration = CjguiWindowFocusRegistration(activationPrefixGate, focusRequests,
            installedSource, instanceToken, nativeLifetime, nativeOutcome, scenes,
            selectionCompletionPublication, selectionRestore, textBinding, textSelectionTransfer)
        this.focusNavigation = CjguiWindowFocusNavigation(focusPublication, focusRegistration,
            nativeLifetime, nativeOutcome, pageFocus, projectedFocus, scenes, focusRequests, scrollState,
            acceptedSemanticBindings, identityRegistry)
        this.inputFeedback = CjguiWindowInputFeedback(acceptedSemanticBindings, controller, displayEffects,
            focusNavigation, focusPublication, hoverState, layerFocus, pressState, projectedFocus, scenes,
            this.pressMotion)
        this.interactionStage = CjguiWindowInteractionStage(sceneNodeWriter, projectedFocus, scenes,
            projectionRevisions, dataTransferState, diagnostics, nativeLifetime, nativeOutcome, ownerTurns,
            inputLinkTrace, commandState, windowBackground, interactionPaint, inputFeedback,
            passMetrics, animationDriver, platformAppearance, refreshState)
        this.candidateObserver = CjguiWindowCandidateObserver(controller, nativeLifetime, nativeOutcome,
            startup, ownerTurns, candidateBasis, preparation, layoutPreparation, scenes, refreshState, textBinding,
            projectedFocus, pointerInput, scrollState, candidateFailureTrace, preparationCorrelation,
            textSelectionTransfer, ownerHandoff, preparationHandoffTraceEnabled)
        this.candidateConfiguration = CjguiWindowCandidateConfiguration(nativeLifetime, startup, nativeOutcome,
            ownerTurns, commandState, diagnostics, candidateObserver, composition, scenes, textBinding)
        this.semanticEligibility = CjguiWindowSemanticEligibility(projectionRevisions, scenes, diagnostics,
            candidateSelectionState, selectionGeometry, candidateBasis, textSelectionTransfer, textBinding,
            installedSource, windowBackground, dataTransferState)
        this.selectionRestoration = CjguiWindowSelectionRestoreLifecycle(selectionRestore, selectionRestoreTrace,
            nativeLifetime, ownerTurns, nativeOutcome, textBinding, textSelectionTransfer, caretInput, ownerHandoff,
            controller, composition, initialTextFocus, modalReturns, layerFocus, scenes, projectedFocus, instanceToken,
            pointerInput, candidateObserver, textSessionCounters, focusRegistration, selectionCompletionPublication)
        let candidateRollback = CjguiWindowCandidateRollback(layoutPreparation, interactionPaint, viewState,
            identityRegistry, diagnostics, nativeLifetime, ownerTurns, scenes, passMetrics, refreshState,
            selectionRestoration)
        this.candidateCancellation = CjguiWindowCandidateCancellation(nativeLifetime, nativeOutcome, startup,
            ownerTurns, candidateObserver, preparation, layoutPreparation, candidateRollback, refreshState,
            selectionRestoration, focusRegistration)
        this.projectionRefresh = CjguiWindowProjectionRefresh(candidateCancellation, controller, diagnostics,
            refreshState, projectionRevisions, scenes, eventSchedule, presentSettlement, preparation,
            layoutPreparation, selectionRestore, nativeOutcome)
        this.modalFocus = CjguiWindowModalFocus(modalReturns, layerFocus, scenes, nativeLifetime, nativeOutcome,
            projectedFocus, pageFocus, focusRegistration, focusNavigation, focusPublication, selectionRestore,
            selectionRestoration, selectionCompletionPublication, projectionRefresh)
        this.textOwnerOperations = CjguiWindowTextOwnerOperations(nativeLifetime, textBinding, ownerHandoff,
            caretInput, selectionRestoration, candidateObserver, projectionRefresh, initialTextFocus)
        this.capturedRangeInput = CjguiWindowCapturedRangeInput(nativeLifetime, instanceToken, textBinding,
            textSelectionTransfer, ownerHandoff, textOwnerOperations, textSessionCounters, controller, scenes,
            installedSource, localText, proxyRecovery, ownerTurns)
        this.selectionReceipts = CjguiWindowSelectionReceipts(selectionCompletionPublication, textSelectionTransfer,
            textBinding, nativeLifetime, nativeOutcome, scenes, pointerInput, scrollState, controller,
            candidateObserver, detachedSourceReading, selectionRestoration, projectionRefresh, displayEffects,
            selectionPaintState, candidateSelectionState, frameObservation, inputLinkTrace, commandState,
            textPositions, focusPublication, ownerHandoff, caretInput)
        this.selectionInstallation = CjguiWindowSelectionInstallation(selectionRestoration, selectionRestore,
            selectionReceipts, textSelectionTransfer, textBinding, nativeLifetime, nativeOutcome, ownerTurns,
            scenes, focusRegistration, focusNavigation, focusPublication, projectionRefresh, candidateCancellation,
            caretInput, textPositions, instanceToken)
        this.compositionDelivery = CjguiWindowCompositionDelivery(composition, controller, nativeLifetime,
            instanceToken, textBinding, scenes, projectedFocus, focusPublication, selectionReceipts,
            ownerHandoff, textOwnerOperations, textSessionCounters, proxyRecovery, localText)
        this.proxyRestoration = CjguiWindowProxyRestoration(proxyRecovery, projectionRefresh, candidateBasis,
            textBinding, nativeLifetime, projectedFocus, scenes, textSessionCounters, presentSettlement,
            focusPublication, focusRegistration, installedSource, instanceToken)
        this.presentationSurface = CjguiWindowPresentationSurface(textBinding, nativeLifetime, nativeOutcome,
            scenes, composition, projectedFocus, focusPublication, focusRegistration, candidateCancellation,
            commandState, caretInput, ownerHandoff)
        this.wheelPreparation = CjguiWindowWheelPreparation(preparation, layoutPreparation, candidateBasis,
            sceneNodeWriter, nativeLifetime, scenes, scrollState, eventSchedule, refreshState, projectionRefresh,
            diagnostics, inputLinkTrace, presentSettlement, selectionRestoration, controller, instanceToken)
        this.preparedScheduling = CjguiWindowPreparedScheduling(candidateBasis, candidateCancellation,
            candidateObserver, projectionRefresh, eventSchedule, ownerTurns, sceneNodeWriter, preparation,
            nativeLifetime, nativeOutcome)
        this.pointerAccess = CjguiWindowPointerContext(instanceToken, controller, pointerCapture, scrollState,
            selectionRestore, layerFocus, nativeLifetime, scenes, textBinding, presentSettlement, candidateFailureTrace,
            acceptedSemanticBindings, selectionReceipts, projectionRefresh, focusPublication, candidateObserver)
        this.projectionFailure = CjguiWindowProjectionFailure(candidateObserver, candidateRollback,
            selectionRestoration, modalReturns, pointerInput, pointerAccess, nativeLifetime, nativeOutcome,
            startup, displayEffects, refreshState, inputLinkTrace, preparation)
        this.acceptedInput = CjguiWindowAcceptedInput(scenes, acceptedSemanticBindings, scrollState, pointerInput,
            pointerAccess, inputFeedback, eventSchedule, presentationSurface, commandState, dataTransferState,
            transferLedger, nativeLifetime)
        this.geometryReader = CjguiWindowSelectionGeometryReader(selectionGeometry, textBinding, nativeLifetime,
            instanceToken, scenes, projectionRevisions, acceptedSemanticBindings)
        this.geometryQueries = CjguiWindowTextGeometryQueries(nativeLifetime, scenes, pointerInput, pointerAccess,
            inputLinkTrace, textPositions, textBinding, candidateSelectionState, instanceToken)
        this.layoutSliceWork = CjguiWindowLayoutSliceWork(nativeLifetime, ownerTurns, diagnostics, passMetrics,
            textMeasurerState)
        this.staticLayoutAdvance = CjguiWindowStaticLayoutAdvance(controller, layoutPreparation, candidateBasis,
            candidateCancellation, ownerTurns, identityRegistry, viewState, passMetrics, diagnostics, textMeasurerState,
            layoutSliceWork)
        this.staticCandidateBuilder = CjguiWindowStaticCandidateBuilder(layoutPreparation, candidateBasis,
            identityRegistry, commandState, viewState, scenes, nativeLifetime, textMeasurerState, candidateObserver,
            refreshState)
        this.nativePreparation = CjguiWindowNativePreparationFlow(commandState, nativeOutcome, candidateCancellation,
            sceneNodeWriter, caretInput, ownerHandoff, scrollState, ownerTurns, candidateObserver, projectionFailure,
            inputLinkTrace, nativeLifetime)
        this.selectionSubmission = CjguiWindowSelectionSubmission(pointerInput, pointerAccess, selectionRestoration,
            selectionInstallation, activationPrefixGate, pressState, acceptedSemanticBindings, projectionRevisions,
            projectionRefresh)
        this.selectionInput = CjguiWindowSelectionInput(textBinding, nativeLifetime, scenes, ownerTurns,
            selectionRestoration, focusRegistration, projectionRefresh, selectionCompletionPublication,
            textSelectionTransfer, ownerHandoff, initialTextFocus, focusPublication, controller,
            selectionGeometry, textPositions, instanceToken)
        this.textSessionLifecycle = CjguiWindowTextSessionLifecycle(nativeLifetime, nativeOutcome, instanceToken,
            textBinding, caretInput, selectionCompletionPublication, composition, ownerHandoff, initialTextFocus,
            selectionPaintState, activationPrefixGate, focusRequests, candidateCancellation, focusRegistration,
            textSessionCounters, selectionGeometry, selectionInput, detachedSourceReading, textOwnerOperations)
        this.plainNavigation = CjguiWindowPlainNavigation(nativeLifetime, scenes, textBinding, textSelectionTransfer,
            textPositions, selectionSubmission, textSessionCounters, composition)
        this.inputReceipts = CjguiWindowInputReceipts(scenes, textBinding, capturedRangeInput, selectionRestoration,
            textOwnerOperations, pointerInput, activationPrefixGate, ownerTurns, commandState, modalReturns, textSessionCounters)
        this.keyInput = CjguiWindowKeyInput(scenes, nativeLifetime, textBinding, textSessionCounters, composition,
            detachedSourceReading, inputFeedback, pointerInput, scrollState, controller, textOwnerOperations,
            caretInput, nativeOutcome, textPositions, focusPublication)
        this.nodeInput = CjguiWindowNodeInput(scenes, acceptedSemanticBindings, pressState, controller,
            nativeLifetime, focusPublication, projectedFocus, focusRegistration, projectionRefresh, inputFeedback, textBinding,
            composition, textSessionCounters, proxyRecovery, modalReturns, layerFocus, commandState,
            activationPrefixGate, scrollState, inputLinkTrace, focusScrollTrace, refreshState, ownerTurns,
            animationDriver, selectionRestoration, localText)
        this.nativeEvents = CjguiWindowNativeEventDispatch(selectionInput, closeRequests, inputFeedback, pointerInput, pointerAccess, inputLinkTrace,
            ownerTurns, nativeLifetime, nativeOutcome, controller, dataTransferState,
            transferLedger, commandState, contextMenu, focusPublication,
            caretInput, compositionDelivery, textSelectionTransfer)
        this.layoutScenePreparation = CjguiWindowLayoutScenePreparation(viewState, passMetrics, diagnostics,
            interactionStage, interactionPaint, animationDriver, textMeasurerState, startup, projectionFailure,
            scenes, pressState, acceptedSemanticBindings)
        this.layoutCandidateInputs = CjguiWindowLayoutCandidateInputs(controller, identityRegistry, diagnostics,
            startup, commandState, modalFocus, dataTransferState, projectionFailure)
        this.sceneBatchPreparation = CjguiWindowSceneBatchPreparation(instanceToken, controller, diagnostics,
            sceneNodeWriter, nativeLifetime, projectedFocus, acceptedSemanticBindings, startup, nativeOutcome)
        let sessionReset = CjguiWindowSessionReset(nativeLifetime, nativeOutcome, transferLedger, scenes,
            acceptedSemanticBindings, scrollState, projectionFailure, refreshState, eventSchedule, startup,
            displayEffects, windowBackground, diagnostics, closeRequests, passMetrics, layoutPreparation,
            projectionRevisions, pointerCapture, hoverState, pressState, textMeasurerState, identityRegistry,
            animationDriver, motionClock, interactionPaint, projectedFocus, localText, pointerInput,
            pointerAccess, focusPublication, layerFocus, pageFocus)
        this.sessionRetirement = CjguiWindowSessionRetirement(nativeLifetime, nativeOutcome, controller,
            closeRequests, exitReadiness, fileChoice, selectionRestoration, candidateCancellation, projectionRefresh,
            pointerInput, viewState, scrollState, transferLedger, textSessionLifecycle, sessionReset,
            activationPrefixGate, projectionFailure)
        this.startupSequence = CjguiWindowStartupSequence(nativeLifetime, nativeOutcome, nativeSurface,
            startup, ownerTurns, diagnostics, scenes, refreshState, presentSettlement, layoutPreparation,
            projectionRefresh, sessionReset, sessionRetirement)
        this.semanticPublication = CjguiWindowSemanticPublication(identityRegistry, focusNavigation, projectionRefresh,
            scenes, projectionRevisions, commandState, candidateSelectionState, dataTransferState, transferLedger,
            nativeLifetime, displayEffects)
        this.acceptedFocusRestoration = CjguiWindowAcceptedFocusRestoration(focusNavigation, selectionRestoration,
            focusScrollTrace, nativeLifetime, ownerTurns, refreshState, projectedFocus)
        this.semanticPresentation = CjguiWindowSemanticPresentation(viewState, pointerInput, scenes, nativeLifetime,
            displayEffects, diagnostics, platformAppearance, interactionPaint, animationDriver)
        this.nativeCandidateConstruction = CjguiWindowNativeCandidateConstruction(viewState, selectionRestoration,
            textBinding, scenes, refreshState, nativeLifetime, projectedFocus, inputLinkTrace)
        this.scrollOrigin = CjguiWindowScrollOriginRebase(nativeLifetime, presentSettlement, textBinding, projectedFocus, instanceToken)
        this.inputDrain = CjguiWindowInputDrain(inputReceipts, keyInput, nodeInput, nativeEvents,
            eventSchedule, ownerTurns, nativeLifetime, wheelPreparation, candidateCancellation, diagnostics,
            contextMenu, focusRequests, scrollState, selectionSubmission, sessionRetirement, inputLinkTrace,
            focusScrollTrace, refreshState, nativeOutcome, inputFeedback)
    }

    // Opening, closing and owner turns

    /// Share one allowance across the consumer's complete serialized loop.
    /// Attaching does not begin/reset it, including inside callbacks.
    public func useOwnerTurnBudget(budget: CjguiOwnerTurnBudget): Unit {
        ownerTurns.useExplicitBudget(budget, candidateCancellation)
    }

    func attachedOwnerTurnBudget(): ?CjguiOwnerTurnBudget { return ownerTurnBudget }
    func hasExplicitOwnerTurnBudget(): Bool { return ownerTurns.hasExplicitBudget }

    // Ordinary hosts share one stable budget object. Explicit attachments
    // remain caller-owned; adopting a different shared default cancels only
    // that obsolete preparation, through the established change seam.
    func installDefaultOwnerTurnBudget(budget: CjguiOwnerTurnBudget): Unit {
        ownerTurns.installDefaultBudget(budget, candidateCancellation)
    }

    // Attached consumers finish one shared wait only after all sibling hosts
    // and document jobs. This pump still services its accepted FIFO once.
    @When[os == "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool { return eventSchedule.hasActiveOwnerSchedulingRound() }

    @When[os != "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool { return eventSchedule.hasActiveOwnerSchedulingRound() }

    // Only unresolved work or an actual animation/activity needs a short
    // continuation. Quiet windows wait for a native/resource/external signal.
    func ownerIdleWaitAllowance(requestedMs: UInt32, frameworkOwnsTurn!: Bool = false): UInt32 {
        return eventSchedule.ownerIdleWaitAllowance(requestedMs, frameworkOwnsTurn: frameworkOwnsTurn)
    }

    /// (isKey, isMain, isAppActive) for this window.
    public func windowActivationState(): ?(Bool, Bool, Bool) { return cjguiWindowActivationState(sessionToken) }
    /// Bring this window to the front and make it key.
    public func activateWindow(): Bool { return cjguiWindowActivate(sessionToken) }

    /// Report first-frame admission. A pending ticket keeps the session and candidate until a later pump settles startup.
    public func startWithOutcome(): CjguiComposableUiWindowStartOutcome {
        return startWithProjectionPolicy(false)
    }

    // A sibling's cold layout belongs to a later normal application turn,
    // after ready work in existing windows. Native session creation remains
    // synchronous and errors retain the same existing start outcome.
    func startForApplicationWindow(deferInitialProjection: Bool): CjguiComposableUiWindowStartOutcome {
        return startWithProjectionPolicy(deferInitialProjection)
    }

    private func startWithProjectionPolicy(deferInitialProjection: Bool): CjguiComposableUiWindowStartOutcome {
        if (let Some(outcome) <- startupSequence.existingStartOutcome()) { return outcome }
        let turn = match (startupSequence.beginTurn()) {
            case Some(value) => value
            case None => return StartFailed
        }
        try {
            if (!startupSequence.openForStartup(turn)) { return StartFailed }
            var refreshedAtStart = false
            if (!deferInitialProjection) {
                refreshedAtStart = refreshIfNeeded()
            }
            return startupSequence.finishInitialProjection(refreshedAtStart)
        } finally {
            turn.finish()
        }
    }

    /// 兼容入口：Preparing、native 受理（首帧未定）与 Ready 都算窗口已打开，只有真实失败返回假。
    /// 需要区分受理/Ready 的宿主改用 startWithOutcome 与 isStartingPending。
    public func start(): Bool {
        let outcome = startWithOutcome()
        match (outcome) {
            case StartFailed => return false
            case _ => return true
        }
    }

    /// A1：首帧受理状态。native 已收下首帧票据但终态未定；真实 Ready 清零。
    public func isStartingPending(): Bool { return startupSequence.isStartingPending() }
    /// The empty renderer has not received an accepted first scene yet, but a
    /// budgeted startup projection is retained for later owner turns.
    public func isStartingPreparing(): Bool { return startupSequence.isStartingPreparing() }
    /// A1：最近一次「核心收尾未完整」的命名原因（终止收敛可观察出口）；
    /// 空串 = 无未收敛故障。
    public func settlementFault(): String { return presentSettlement.lastFault }
    private func closeStopsNewOwnerWork(): Bool { return nativeLifetime.closeStopsNewOwnerWork() }

    // Application-wide exit never invokes the mutating unbind/close path as
    // preflight. Normal owner turns remain free to settle these dependencies.
    func applicationExitPreflight(ignoreHostCloseDecision!: Bool = false): ?(UInt64, UInt64) {
        return exitReadiness.preflight(closeRequests, ignoreHostCloseDecision: ignoreHostCloseDecision)
    }

    func applicationExitDecisionVersion(): (Int64, Int64) {
        return closeRequests.applicationExitDecisionVersion()
    }

    // The native batch already destroyed this exact generation. Reuse only
    // the existing post-destroy Cangjie retirement; never call close again.
    func markCommittedApplicationExit(token: UInt64): Bool { return nativeLifetime.markApplicationExit(token) }

    func finishCommittedApplicationExit(token: UInt64): Bool {
        return sessionRetirement.finishCommittedApplicationExit(token)
    }

    func retireCommittedApplicationExit(token: UInt64): Bool {
        return markCommittedApplicationExit(token) && finishCommittedApplicationExit(token)
    }

    public func close() {
        contextMenu.cancelRestoredCommand("window_closing")
        sessionRetirement.close()
    }
    // The opt-in single Host keeps native-close and public local-close
    // requests until the original input/selection/present work settles.
    func enableDeferredHostCloseDecision(): Unit { return closeRequests.enableDeferredHostCloseDecision() }

    func serviceDeferredHostCloseDecision(): Bool {
        return sessionRetirement.serviceDeferredHostCloseDecision()
    }

    /// Request the same controller decision as a native close. A refusal keeps the session open.
    public func requestCloseFromApplication(): Bool { return sessionRetirement.requestCloseFromApplication() }

    /// The native window number of this window, so a capture can name the window it wants.
    /// Relying on "the frontmost window" silently produced all-black screenshots.
    func macosSystemWindowState(): ?CjguiMacosApplicationWindowState {
        return nativeSurface.macosSystemWindowState()
    }

    func requestMacosFullScreen(enabled: Bool): Bool { return nativeSurface.requestMacosFullScreen(enabled) }
    public func windowNumber(): Int64 { return nativeLifetime.windowNumber() }
    public func isOpen(): Bool { return isWindowOpen }
    /// Update the live title. A closed session, empty title or renderer refusal leaves the previous title in place.
    public func setWindowTitle(title: String): Bool { return nativeSurface.setWindowTitle(title) }
    /// The title the framework currently holds for this window (the startup
    /// title until a runtime update succeeds).
    public func windowTitle(): String { return nativeSurface.windowTitle() }
    /// Experimental. Read the current native window generation, including initial Preparing and Pending.
    public func liveWindowSessionIdentity(): ?String { return nativeLifetime.liveWindowIdentity() }
    func retainApplicationExitRequest(): Unit { return closeRequests.retainApplicationExitRequest() }
    /// Consume a coalesced standard Quit and clear its native acknowledgement before asking for an application decision.
    public func consumeApplicationExitRequest(): Bool { return closeRequests.consumeApplicationExitRequest() }

    // Projection and presentation

    /// Request a conservative rebuild. Use refreshIfNeeded to reuse an unchanged accepted scene.
    public func refresh(): Bool {
        requestRefresh()
        return refreshIfNeeded()
    }

    /// Mark a real external domain/style change for one coalesced refresh.
    /// Repeated marks before `refreshIfNeeded` intentionally stay one pass.
    public func requestRefresh() { projectionRefresh.request(reason: "request_changed") }

    /// Bounded explicit recovery for a retained, temporarily unavailable
    /// renderer. It never loops or schedules background retries.
    public func retryPendingRefresh(): Bool {
        requestRefresh()
        return refreshIfNeeded()
    }

    /// Start bounded preparation. The ordinary owner loop observes the completed resource version.
    public func prepareImageResource(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        return nativeSurface.prepareImageResource(resourcePath, resourceId, resourceVersion)
    }

    /// Reads existing preparation state only. It does not start I/O, redraw,
    /// or mutate Cangjie application state.
    public func imageResourceStatus(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        return nativeSurface.imageResourceStatus(resourcePath, resourceId, resourceVersion)
    }

    /// Build a projection when the UI revision, viewport or explicit refresh demand requires it.
    public func refreshIfNeeded(): Bool {
        let phaseStarted = ownerTurns.ownerPhaseStarted()
        try {
            if (!isWindowOpen) {
                projectionRefresh.traceGate("closed")
                return false
            }
            // A1 前置结算门：必须先结算原票据，再决定本轮是否提交新候选。它早于
            // viewport 失败判断，因此 PENDING 期间的 viewport 波动不会被误当成新失败。
            let settlementSpan = this.beginOwnerTracePhase(1u32)
            let settledPending = settlePendingPresent()
            this.endOwnerTracePhase(1u32, settlementSpan)
            if (settledPending) {
                projectionRefresh.traceGate("pending_present")
                return false
            }
            if (!sessionRetirement.canProjectAfterSettlement()) { return false }
            if (!eventSchedule.admitProjectionDemand(windowBackground, inputLinkTrace, projectionRefresh)) { return false }
            let nativeStateSpan = this.beginOwnerTracePhase(2u32)
            platformAppearance.observeBeforeProjection(presentSettlement, controller, windowBackground, projectionRefresh,
                nativeLifetime)
            this.endOwnerTracePhase(2u32, nativeStateSpan)
            let viewport = match (nativeSurface.projectionViewport(ownerTurns, candidateCancellation, projectionFailure)) {
                case Some(value) => value
                case None => return false
            }
            let declaredVersion = controller.uiSceneVersion()
            if (!projectionRefresh.retainedWorkAdmitted(ownerTurns)) { return false }
            if (let Some(candidate) <- layoutPreparation.staticLayout()) {
                if (!preparedScheduling.admitsStaticCandidate(candidate, viewport, declaredVersion)) {
                    return syncProjection(viewport, controller.uiSceneVersion())
                }
                return advanceStaticLayoutPreparation(candidate)
            }
            if (let Some(candidate) <- preparation.nativeCandidate()) {
                return continuePreparedCandidate(candidate, viewport, declaredVersion)
            }
            if (let Some(settled) <- projectionRefresh.admitFreshProjection(viewport, declaredVersion,
                windowBackground, ownerTurns, nativeLifetime, startup)) { return settled }
            let synced = syncProjection(viewport, declaredVersion)
            projectionRefresh.traceGate(if (synced) { "sync_accepted" } else { "sync_pending_or_refused" })
            return synced
        } finally {
            ownerTurns.traceOwnerPhase("refresh", phaseStarted)
        }
    }

    /// Whether the window still owes a requested projection or is settling
    /// a candidate. This read does not start or retry a refresh.
    public func hasPendingSceneRefresh(): Bool {
        return isWindowOpen && (refreshState.requested || hasRetainedSceneContinuation())
    }

    // Advance the retained layout candidate under the current owner budget.
    private func advanceStaticLayoutPreparation(candidate: CjguiComposableUiStaticLayoutPreparation): Bool {
        candidateObserver.recordCandidateLifecycle("retain", "layout_preparation")
        let budget = match (ownerTurnBudget) { case Some(value) => value; case None => return false }
        if (!candidate.claimTurn(budget, eventSchedule.inSharedWaitTail)) { return false }
        let preparationStarted = diagnosticTimerStart()
        let trace = cjguiOwnerTraceRecord(3u32, sessionToken, ownerTurns.ownerTraceTurnIdentity(), candidate.attemptId,
            0u64, UInt64.Max, 94u32, 0u64)
        try {
            // Keep the preparation phase to the candidate advance itself;
            // finishProjectionLayout's preparation/commands/native phases own
            // their existing timings. The inner finally records even a
            // no-progress or refusal return.
            let ready = try {
                match (staticLayoutAdvance.advance(candidate, budget)) {
                    case Some(value) => value
                    case None => return false
                }
            } finally {
                candidate.recordPreparationNanoseconds(diagnosticElapsedNanoseconds(preparationStarted))
                passMetrics.recordLayoutPreparationNanoseconds(candidate.totalPreparationNanoseconds())
            }
            let (root, result) = ready
            return finishProjectionLayout(root, result, candidate.participant, candidate.viewport,
                candidate.declaredVersion, candidate.businessOwnerRevision, candidate.candidateVersion,
                candidate.backgroundToken, candidate.backgroundScheme, frozenCommands: Some(candidate.commands),
                selectionPaint: candidate.selectionPaint, candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
                preparationDependency: candidate.preparationDependency)
        } catch (failure: CjguiLayoutPreparationFailure) {
            return projectionFailure.rejectStaticLayout(failure, candidateCancellation, startup)
        } catch (_: Exception) {
            return projectionFailure.rejectStaticLayoutException(candidateCancellation)
        } finally {
            let _ = cjguiOwnerTraceRecord(4u32, sessionToken, ownerTurns.ownerTraceTurnIdentity(), candidate.attemptId,
                0u64, UInt64.Max, 94u32, trace)
        }
    }

    @When[os == "Windows"]
    private func freezeCandidateSelectionObservation(root: CjguiComposableUiNode): ?CjguiSelectionGeometryRequest {
        let request = match (freezeSelectionGeometryRequest()) { case Some(value) => value; case None => return None }
        return cjguiCandidateSelectionObservation(root, request)
    }

    @When[os != "Windows"]
    private func freezeCandidateSelectionObservation(root: CjguiComposableUiNode): ?CjguiSelectionGeometryRequest { return None }

    private func continuePreparedCandidate(candidate: CjguiComposableUiPreparedCandidate,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        let action = match (preparedScheduling.next(candidate, viewport, declaredVersion)) {
            case CjguiWindowPreparedStep.Resolve(resolved) => resolved
            case CjguiWindowPreparedStep.Advance(budget) =>
                let progress = advancePreparedCandidate(candidate, budget)
                preparedScheduling.afterAdvance(candidate, budget, progress)
        }
        match (action) {
            case CjguiWindowPreparedAction.Wait => return false
            case CjguiWindowPreparedAction.Rebuild => return syncProjection(viewport, controller.uiSceneVersion())
            case CjguiWindowPreparedAction.Submit => return submitPreparedCandidate(candidate)
        }
    }

    private func advancePreparedCandidate(candidate: CjguiComposableUiPreparedCandidate,
        budget: CjguiOwnerTurnBudget): Int64 {
        return nativePreparation.advance(candidate, budget, instanceToken, projectionRevisions.acceptedResourceCompletion,
            (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome(), wheelPreparation.stageTraceEnabled)
    }

    private func syncProjection(viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        if (activationPrefixPending()) { return false }
        let phaseStarted = ownerTurns.ownerPhaseStarted()
        let projectionSpan = this.beginOwnerTracePhase(4u32)
        let (participant, frozenBasis) = projectionDeclaration.openAttempt(viewport, refreshState, textBinding,
            candidateBasis, projectedFocus, layoutPreparation, projectionRevisions, textMeasurerState, nativeLifetime, scenes)
        // `Exception` is a recoverable language-level failure, distinct from
        // fatal runtime errors.  A controller can legitimately reject a
        // malformed candidate this way; it must not strand a registry
        // transaction merely because buildUi or a participant hook unwound.
        // We intentionally do not catch `Error`/fatal failures here.
        // This becomes true at the first irreversible accepted-state write.
        // Usually that is after native present and the Cangjie input snapshot;
        // a semantic-only refresh has no native present, but updating its
        // Cangjie containment/command projection is equally irreversible.
        // A later callback failure cannot truthfully be reported as a failed
        // candidate, because one of those accepted views is already live.
        var acceptedCandidate = false
        interactionPaint.openRebaseCandidate(viewport.resizeVersion)
        try {
            let (ownerRevisionBeforeBuild, selectionPaint, declaredRoot, candidateSelection) =
                match (projectionDeclaration.buildValidated(participant, projectionFailure)) {
                    case Some(value) => value
                    case None => return false
                }
            // Scoped resolution intentionally writes numeric IDs so a
            // participant can derive its ordinary command bindings from the
            // declaration it supplied. The rendered candidate is then a deep
            // Cangjie snapshot: another window may reuse that declaration but
            // cannot mutate this window's accepted projection or virtual rows.
            let candidateCloneStarted = diagnosticTimerStart()
            let cloneSpan = this.beginOwnerTracePhase(62u32)
            startupPhase = "candidate_clone"
            let root = declaredRoot.cloneForWindowCandidate()
            modalReturns.settleExitFromRoot(root, layerFocus, sessionToken)
            let selectionObservation = freezeCandidateSelectionObservation(root)
            this.endOwnerTracePhase(62u32, cloneSpan)
            let _ = diagnostics.traceTabsCandidateTree(root)
            // Shared MUTABLE view objects (scroll viewport, split size, active tab
            // page) belong to ONE window. A declaration that hands the same object
            // to a second window is refused deterministically HERE, instead of
            // letting either window move the other's accepted geometry. Ownership
            // is only VALIDATED here and published with the accepted scene, so a
            // candidate that fails later leaves nothing claimed.
            if (let Some(issue) <- projectionDeclaration.validateAndReplace(root, participant, viewState,
                candidateCloneStarted)) {
                return projectionFailure.noteIdentityRefreshFailure(issue)
            }
            if (!projectionDeclaration.prepare(participant)) {
                return projectionFailure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
            }
            let preparedRoot = (ownerRevisionBeforeBuild, selectionPaint, root, candidateSelection, selectionObservation)
            let (candidateWindowBackgroundToken, candidateWindowBackgroundColorScheme, candidateVersion, scrollLayout) =
                match (projectionDeclaration.prepareLayoutBasis(root, participant, layoutPreparation, interactionPaint,
                    projectionFailure, platformAppearance, projectionRevisions)) {
                    case Some(value) => value
                    case None => return false
                }
            if (let Some(budget) <- ownerTurnBudget) {
                if (budget.isActive() && layoutPreparation.canPrepare(root, instanceToken, textBinding.session, candidateBasis, ownerTurns)) {
                    let staticBuilderStarted = diagnosticTimerStart()
                    let buildResult = staticCandidateBuilder.prepare(preparedRoot, frozenBasis, participant, viewport,
                        declaredVersion, candidateVersion,
                        (candidateWindowBackgroundToken, candidateWindowBackgroundColorScheme), scrollLayout, budget)
                    passMetrics.recordStaticCandidateBuilderNanoseconds(
                        diagnosticElapsedNanoseconds(staticBuilderStarted))
                    match (buildResult) {
                        case CjguiStaticCandidateBuildResult.BasisChanged =>
                            return projectionFailure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                                reason: "static_layout_build_basis_changed")
                        case CjguiStaticCandidateBuildResult.CapacityRefused =>
                            return projectionFailure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                                reason: "static_layout_preparation_capacity")
                        case CjguiStaticCandidateBuildResult.Prepared(candidate) =>
                            return advanceStaticLayoutPreparation(candidate)
                    }
                }
            }
            let layoutResult = layoutSliceWork.measure(root, viewport, candidateVersion, layoutPreparation,
                identityRegistry, scrollLayout, startup)
            return finishProjectionLayout(root, layoutResult, participant, viewport, declaredVersion,
                ownerRevisionBeforeBuild, candidateVersion, candidateWindowBackgroundToken,
                candidateWindowBackgroundColorScheme, selectionPaint: selectionPaint,
                candidateSelection: candidateSelection, selectionObservation: selectionObservation, preparationDependency: frozenBasis[2])
        } catch (e: Exception) {
            let _ = e
            if (acceptedCandidate) {
                // Do not invoke participant rollback after native present or
                // a semantic-only Cangjie acceptance. The only honest
                // recovery boundary is a terminal close; reopening starts a
                // new transaction from durable application state.
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            // The participant API is Cangjie-only bookkeeping. Its rollback
            // implementation is required to be total/idempotent so an
            // ordinary controller exception can return to the accepted scene
            // and one later explicit retry may begin a fresh candidate.
            if (let Some(value) <- participant) {
                value.rollbackSceneRefresh("candidate_exception_after_${startupPhase}")
            }
            identityRegistry.rollbackCandidate()
            startupPhase = "candidate_exception_after_${startupPhase}"
            return projectionFailure.noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        } finally {
            interactionPaint.closeRebaseCandidate()
            this.endOwnerTracePhase(4u32, projectionSpan)
            ownerTurns.traceOwnerPhase("sync_projection", phaseStarted)
        }
    }

    private func finishProjectionLayout(root: CjguiComposableUiNode,
        layoutResult: CjguiComposableUiLayoutResult,
        participant: ?CjguiComposableUiSceneRefreshParticipant, viewport: InternalRendererViewportResult,
        declaredVersion: Int64, ownerRevisionBeforeBuild: Int64, candidateVersion: Int64,
        candidateWindowBackgroundToken: String, candidateWindowBackgroundColorScheme: UInt32,
        frozenCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        selectionPaint!: ?CjguiInstalledSelectionCompletion = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        preparationDependency!: ?Int64 = None): Bool {
        var acceptedCandidate = false
        try {
            let (scene, paintScene, nodes) = match (layoutScenePreparation.prepare(root, layoutResult, participant)) {
                case Some(value) => value
                case None => return false
            }
            // The command menu and native scene must use one compact mapping:
            // AppKit can gate equal shortcuts by the same focus domain which
            // the Cangjie input route revalidates after FIFO delivery.
            let (inputScopes, candidateCommands, candidateDataTransferBindings, candidateBusinessOwnerRevision) =
                match (layoutCandidateInputs.prepare(root, scene, paintScene, frozenCommands, participant,
                    ownerRevisionBeforeBuild)) {
                    case Some(value) => value
                    case None => return false
                }
            if (semanticEligibility.allows(paintScene, viewport, candidateBusinessOwnerRevision,
                candidateSelection, selectionObservation, candidateWindowBackgroundToken,
                candidateWindowBackgroundColorScheme, candidateDataTransferBindings)) {
                // Transparent non-interactive grouping nodes can change only their
                // containment while leaving every rendered/hit-testable node
                // identical. Their native bounds are not pixels, but their tree
                // still is external context. Publish a new Cangjie projection
                // revision without a redundant Metal submission. Keep
                // scenes.input at the last native snapshot: native events
                // still carry that snapshot's version.
                // This branch has no native present, but from here it is about to
                // write accepted Cangjie state and promote the participant's
                // commands.  Mark that real acceptance boundary before either
                // write so an application callback cannot trigger a false
                // rollback of the already-published semantic candidate.
                startupPhase = "semantic_menu"
                traceTabsCandidateScene("semantic_candidate", paintScene)
                if (!commandState.replaceNativeCommandMenu(candidateCommands, UInt64(scenes.input.version), inputScopes,
                    paintScene, true, candidateBusinessOwnerRevision)) {
                    return projectionFailure.rejectParticipantCandidate(participant, lastNativeStatus)
                }
                if (!viewState.canCommitStagedSceneViewports()) {
                    return projectionFailure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                        reason: "scroll_origin_anchor_superseded")
                }
                acceptedCandidate = true
                semanticPublication.publish(root, paintScene, candidateVersion, participant, candidateCommands,
                    candidateSelection, candidateDataTransferBindings)
                semanticPresentation.publishLayout(root)
                reconcileScrollActivitiesAfterAcceptance()
                semanticPresentation.finishVisuals()
                // 2026-09-26(B2):随 accept 一起发布三个几何版本 —— 此前三者恒为 1,
                // 使 declareTextInteraction 的 stale_layout 守卫永不触发;写入后守卫才真正生效
                // (契约 implementation order 3:版本/覆盖不匹配时保留既有具名 pending)。
                geometryContentVersion = declaredVersion
                geometryLayoutVersion = semanticSelectionGeometryVersion(candidateVersion)
                geometryTransformVersion = geometryTransformVersion + 1
                projectionRevisions.recordAcceptedOwner(declaredVersion, candidateBusinessOwnerRevision)
                projectionRevisions.recordAcceptedViewport(viewport.resizeVersion, viewport.resourceCompletionVersion)
                refreshState.pause("none")
                promoteAcceptedSelectionGeometry(selectionObservation)
                // A semantic-only acceptance still clears a failure recorded by
                // an earlier rejected candidate: leaving it set would tell an
                // external operator that the window is still broken after it
                // recovered.
                semanticPresentation.commitLayout(layoutPreparation, nativeOutcome)
                pointerInput.reconcilePointerCaptureAfterProjection(pointerContext())
                pointerInput.publishMacTextPointerBeginFrame(pointerContext())
                semanticPresentation.finish(inputFeedback, eventSchedule, pressState, acceptedSemanticBindings,
                    projectionFailure, ownerTurns, passMetrics)
                return true
            }
            let candidate = nativeCandidateConstruction.prepare(root, paintScene, participant, viewport,
                (declaredVersion, candidateBusinessOwnerRevision, preparationDependency), candidateCommands,
                candidateDataTransferBindings, (candidateWindowBackgroundToken, candidateWindowBackgroundColorScheme),
                nodes, inputScopes, (selectionPaint, candidateSelection, selectionObservation))
            if (!nativeCandidateConstruction.admit(candidate, modalFocus, modalReturns, projectionFailure,
                preparation, ownerTurns, candidateObserver)) {
                if (candidate.canContinueInTurn() &&
                    preparation.nativeCandidate().map({ held => held.preparationId }) == Some(candidate.preparationId) &&
                    !nativeLifetime.closeStopsNewOwnerWork() &&
                    eventSchedule.admitProjectionDemand(windowBackground, inputLinkTrace, projectionRefresh)) {
                    return continuePreparedCandidate(candidate, viewport, declaredVersion)
                }
                return false
            }
            return submitPreparedCandidate(candidate)
        } catch (e: Exception) {
            let _ = e
            if (acceptedCandidate) {
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            if (let Some(value) <- participant) { value.rollbackSceneRefresh("candidate_exception_after_${startupPhase}") }
            identityRegistry.rollbackCandidate()
            startupPhase = "candidate_exception_after_${startupPhase}"
            return projectionFailure.noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
    }

    // 0 = pending, 1 = ready/fallback, 3 = terminal failure.











    private func finishAcceptedPreparedCandidate(candidate: CjguiComposableUiPreparedCandidate,
        frameIndex: Int64, readbackCompleted: UInt8): Bool {
        return finishAcceptedScene(root: candidate.root, paintScene: candidate.paintScene,
            previouslySubmittedScene: candidate.previousScene, participant: candidate.participant,
            candidateCommands: candidate.commands, candidateDataTransferBindings: candidate.transfers,
            declaredVersion: candidate.declaredVersion, candidateBusinessOwnerRevision: candidate.businessOwnerRevision,
            viewportResizeVersion: candidate.viewport.resizeVersion,
            viewportResourceCompletionVersion: candidate.viewport.resourceCompletionVersion,
            frameIndex: frameIndex, readbackCompleted: readbackCompleted,
            windowBackgroundToken: candidate.backgroundToken, windowBackgroundColorScheme: candidate.backgroundColorScheme,
            consumedRequestEpoch: candidate.requestEpoch, selectionTransfer: candidate.selectionTransfer,
            candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
            residentSource: candidate.residentSource, modalReturn: candidate.modalReturn)
    }

    private func submitPreparedCandidate(candidate: CjguiComposableUiPreparedCandidate): Bool {
        let submitSpan = this.beginOwnerTracePhase(78u32, request: candidate.preparationId)
        let participant = candidate.participant
        let paintScene = candidate.paintScene
        let nodes = candidate.packet.sceneNodes
        let viewport = candidate.viewport
        let resourceCompletionChanged = viewport.resourceCompletionVersion != projectionRevisions.acceptedResourceCompletion
        var acceptedCandidate = false
        try {
            if (!sceneBatchPreparation.beginCandidateStage(candidate, viewState, projectionRevisions,
                projectionFailure)) { return false }
            let stageAndSubmitStarted = diagnosticTimerStart()
            if (!sceneBatchPreparation.stage(candidate, nodes, resourceCompletionChanged, stageAndSubmitStarted,
                candidateConfiguration, candidateCancellation, projectionFailure, preparation, ownerTurns, refreshState,
                candidateObserver, dataTransferState)) {
                return false
            }
            if (!selectionRestoration.prepareCandidateForSubmit(candidate, candidateSelectionState, selectionReceipts,
                selectionSubmission, preparation, refreshState, projectionFailure)) { return false }
            // Selection preparation can retain this already-promoted packet
            // over several turns. Acquire only after it is Ready, so A paint
            // keeps its display opportunities while B is still being built.
            // A window keeps its application budget between turns. Outside an
            // active turn its deadline is zero, so use the existing direct
            // preparation path instead of admitting an invalid owned request.
            if (!sceneBatchPreparation.prepareMenuAndDrawable(candidate, ownerTurns, preparation, refreshState,
                candidateObserver, nativePreparation, commandState, candidateConfiguration, candidateCancellation,
                projectionFailure)) { return false }
            if (!sceneBatchPreparation.preparePresentation(candidate, caretInput, viewState, projectionFailure)) {
                return false
            }
            if (candidate.selectionTransfer.isNone()) {
                pointerInput.offerMacTextCaptureContinuation(pointerContext(), paintScene)
            }
            if (!modalFocus.stageCandidateReturn(candidate, projectionFailure, contextMenu)) { return false }
            composition.stagePointerPresentationProjection(candidate, nativeLifetime, instanceToken, textBinding,
                scenes, projectedFocus, inputLinkTrace)
            let frame = internalRendererPresentComposableScene(sessionToken)
            if (!sceneBatchPreparation.settleSubmittedFrame(candidate, stageAndSubmitStarted, frame.status,
                frame.ticketId, candidateObserver, passMetrics, preparation, presentSettlement,
                candidateCancellation, projectionFailure)) {
                return false
            }
            acceptedCandidate = true
            candidateObserver.traceFallbackCandidate(10u32, lastNativeStatus, candidate, 0u64)
            return finishAcceptedPreparedCandidate(candidate, Int64(frame.frameIndex), frame.readbackCompleted)
        } catch (_: Exception) {
            if (acceptedCandidate) {
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) {
                candidate.packet.cancelNativeWithOutcome(candidate, nativeOutcome)
            }
            return projectionFailure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                selectionTransfer: candidate.selectionTransfer, reason: "prepared_candidate_exception")
        } finally {
            if (!acceptedCandidate) {
                if (let Some(intent) <- candidate.modalReturn) {
                    let retained = match (preparation.nativeCandidate()) {
                        case Some(value) => value.preparationId == candidate.preparationId
                        case None => false
                    }
                    let pending = match (presentSettlement.pending()) {
                        case Some(value) => match (value.modalReturn) {
                            case Some(returning) => returning.request == intent.request
                            case None => false
                        }
                        case None => false
                    }
                    if (!retained && !pending) {
                        selectionRestoration.terminateModalCandidate(intent,
                            if (lastNativeFailure != "none") { lastNativeFailure } else { "candidate_rejected" })
                    }
                }
            }
            this.endOwnerTracePhase(78u32, submitSpan, request: candidate.preparationId)
        }
    }

    // Internal native focus metadata is a projection of the same tabs state
    // that owns page selection. The native side chooses one Tab stop per group
    // and falls back to its first enabled title if the selected key vanished.
    private func stageNativeSemanticMetadata(index: Int64, node: CjguiComposableUiLayoutNode): Int32 {
        return cjguiStageNativeSemanticMetadata(sceneNodeWriter, sessionToken, index, node)
    }

    /// Stage every resolved node's exact visual geometry even when its integer
    /// POD was COW-reused. The native candidate owns this snapshot until
    /// presentation succeeds or the whole candidate is discarded.
    private func stageNativeVisualGeometry(scene: CjguiComposableUiScene): Int32 {
        return sceneNodeWriter.stageVisualGeometry(sessionToken, scene)
    }

    // A submitted candidate or interaction frame is the owner's first visual
    // frame. Until its exact drawable reports a presentation terminal, only
    // follow-up animation/interaction submissions are coalesced. Input drain,
    // domain dispatch and full projection refresh never consult this gate.
    private func coalesceFollowUpInteractionPaint(): Bool {
        if (!firstFramePresentationGate.needsNativeObservation) { return false }
        let (status, drawableRequest, terminal) = internalRendererFirstFramePresentation(sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            firstFramePresentationGate.reset()
            return false
        }
        let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        if (!firstFramePresentationGate.shouldCoalesce(drawableRequest, terminal, Int64(now))) {
            return false
        }
        eventSchedule.deferPaint()
        return true
    }

    // A present that did not submit this frame must not keep the old native
    // request in custody. A newer consumed request starts a fresh window.
    private func invalidateFirstFramePresentationCustody(): Unit {
        if (!firstFramePresentationGate.needsNativeObservation) { return }
        let (status, drawableRequest, _) = internalRendererFirstFramePresentation(sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            firstFramePresentationGate.reset()
        } else {
            firstFramePresentationGate.invalidate(drawableRequest)
        }
    }

    /// Service a retained candidate whose exact drawable is already Ready
    /// before unrelated external/input work in this woken owner turn.
    func serviceReadyRetainedCandidateBeforeInput(afterSharedWait!: Bool = false): Bool {
        let candidate = match (preparation.nativeCandidate()) {
            case Some(value) => value
            case None => return false
        }
        if (!cjguiShouldServiceReadyCandidateBeforeInput(isWindowOpen, this.closeStopsNewOwnerWork(), true,
            internalRendererRetainedCandidateDrawableReady(sessionToken, candidate.preparationId,
                UInt64(candidate.paintScene.version)))) { return false }
        let previous = eventSchedule.enterWaitTail(afterSharedWait)
        try { return refreshIfNeeded() } finally { eventSchedule.leaveWaitTail(previous) }
    }

    // Submit a paint-only frame when the current owner, scene and drawable permit it.
    private func refreshInteractionPaintIfNeeded(): Bool {
        if (let Some(finished) <- eventSchedule.gateInteractionPaint()) { return finished }
        // A1 前置结算门：有未决票据时不提交交互投影，否则会与在途候选争用
        // native 的唯一未确认槽，让原候选被裁决两次。
        if (settlePendingPresent()) {
            return false
        }
        let candidateBusinessOwnerRevision = match (interactionStage.eligibleOwnerRevision(controller,
            projectionRefresh, eventSchedule)) { case Some(value) => value; case None => return false }
        // Coalesce only the redundant follow-up frame. The deferred-paint flag
        // keeps the newest animation/interaction intent for the terminal wake.
        if (coalesceFollowUpInteractionPaint()) { return false }
        let (paintScene, candidateVersion, interactionDataTransferBindings, stageStarted) =
            match (interactionStage.resolveAndStage(candidateBusinessOwnerRevision)) {
            case CjguiWindowInteractionStageResult.Unchanged => return true
            case CjguiWindowInteractionStageResult.Failed(status) => return projectionFailure.noteInteractionPaintFailure(status)
            case CjguiWindowInteractionStageResult.NeedsProjection =>
                requestRefresh()
                eventSchedule.deferPaint()
                interactionStage.releaseDrawable()
                return false
            case CjguiWindowInteractionStageResult.AwaitDrawable =>
                eventSchedule.deferPaint()
                return false
            case CjguiWindowInteractionStageResult.Ready(scene, version, bindings, started) => (scene, version, bindings, started)
        }
        let selectionObservation = geometryReader.selectionObservationForInteraction(this)
        let frame = match (interactionStage.submit(paintScene, interactionDataTransferBindings, stageStarted,
            selectionObservation, presentSettlement, eventSchedule, projectionFailure)) {
            case CjguiWindowInteractionSubmitResult.Accepted(value) => value
            case CjguiWindowInteractionSubmitResult.Finished(done) =>
                // A real present failure (including a missing drawable after
                // the lease was consumed) must not leave follow-up paint
                // waiting on an unsubmitted frame. Gate refusals before
                // consumption keep the existing custody.
                if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING &&
                    nativeOutcome.status != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
                    invalidateFirstFramePresentationCustody()
                    if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE) {
                        eventSchedule.deferPaint()
                    }
                }
                return done
        }
        return finishAcceptedInteractionPaint(paintScene: paintScene, issuedVersion: candidateVersion,
            dataTransferBindings: interactionDataTransferBindings, nativeFrame: frame.frameIndex,
            readbackCompleted: frame.readbackCompleted, consumedRequestEpoch: None, selectionObservation: selectionObservation)
    }

    private func stageResidentSourceForCandidate(candidate: CjguiComposableUiPreparedCandidate): Int32 {
        candidate.residentSource = caretInput.residentSourceForCandidate(candidate, ownerHandoff, scrollState)
        let resident = match (candidate.residentSource) { case Some(value) => value; case None => return CJGUI_INTERNAL_RENDERER_OK }
        candidate.residentSourceGeneration = resident.viewport.requestGeneration()
        return internalRendererStageResidentTextSource(candidate.session, candidate.preparationId,
            resident.completed, resident.container.nodeId, resident.container.resourceId)
    }

    private func finishAcceptedScene(root!: CjguiComposableUiNode, paintScene!: CjguiComposableUiScene,
        previouslySubmittedScene!: CjguiComposableUiScene, participant!: ?CjguiComposableUiSceneRefreshParticipant,
        candidateCommands!: ArrayList<CjguiComposableUiCommand>,
        candidateDataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, declaredVersion!: Int64,
        candidateBusinessOwnerRevision!: Int64,
        viewportResizeVersion!: UInt64, viewportResourceCompletionVersion!: UInt64, frameIndex!: Int64,
        readbackCompleted!: UInt8, windowBackgroundToken!: String,
        windowBackgroundColorScheme!: UInt32,
        consumedRequestEpoch!: Int64,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        candidateObserver.traceFallbackAccepted(paintScene.version, previouslySubmittedScene.version, consumedRequestEpoch, selectionTransfer)
        let traceModalAcceptance = modalReturns.traceEnabled() &&
            (layerFocus.modalLayerId().size > 0 || cjguiTopModalFocusLayer(root).isSome())
        if (traceModalAcceptance) { selectionRestoration.traceModalCandidate("accept_before", root, paintScene) }
        let phaseStarted = this.beginOwnerTracePhase(106u32)
        try {
            if (focusScrollTrace.isFocusScrollActive()) {
                this.traceFocusScrollLine("accept", "base_scene=${previouslySubmittedScene.version} scene=${paintScene.version} " +
                    "frame=${frameIndex} consumed_epoch=${consumedRequestEpoch}")
                this.traceFocusScrollScene("accepted_before", previouslySubmittedScene, scenes.root)
            }
            let focusScrollOffsets = scrollState.freezeFocusedScrollOffsets(previouslySubmittedScene, paintScene,
                projectedFocus.nodeId, instanceToken)
            this.traceViewportCommit("before", paintScene, previouslySubmittedScene.version)
            finalizeWorkloadAttempt("accepted", acceptedScene: paintScene.version, acceptedFrame: frameIndex)
            acceptedInput.acceptRendered(root, paintScene, ownerTurns)
            let (successor, authorFocusSuperseded) = selectionReceipts.acceptSceneChoice(residentSource,
                selectionTransfer, candidateSelection, focusRegistration, modalReturns)
            acceptedInput.certifySliderBeforeParticipantCommit()
            // Publish these three versions at the same accepted native boundary as
            // the visual sidecar. Interaction-paint-only frames leave them alone;
            // rejected candidates cannot advance any of them.
            geometryContentVersion = declaredVersion
            geometryLayoutVersion = paintScene.version
            geometryTransformVersion = geometryTransformVersion + 1
            var partStarted = ownerTurns.ownerPhaseStarted()
            presentationSurface.reconcile()
            ownerTurns.traceOwnerPhase("accepted_text_surface", partStarted)
            let viewSpan = this.beginOwnerTracePhase(107u32)
            try {
                semanticPresentation.prepareAcceptedLayout(root)
                reconcileScrollActivitiesAfterAcceptance()
                this.traceViewportCommit("accepted", paintScene, previouslySubmittedScene.version, frame: frameIndex)
                if (let Some(session) <- textBinding.session) {
                    this.recordInstalledScrollOriginSource(session, projectedFocus.nodeId)
                }
                // B2: a tab switch is presented by THIS scene, so the page the person
                // switched to restores its own valid focus/selection now. It runs only
                // here, where `scenes.input` is the scene just accepted.
                focusNavigation.restorePageFocusAfterAcceptedScene(allowRestore: !authorFocusSuperseded)
                framePublication.publishFullFrame(paintScene, frameIndex, readbackCompleted,
                    windowBackgroundToken, windowBackgroundColorScheme)
                framePublication.commitFullProjection(declaredVersion, candidateBusinessOwnerRevision, paintScene,
                    frameIndex, viewportResizeVersion, viewportResourceCompletionVersion, consumedRequestEpoch)
            } finally {
                this.endOwnerTracePhase(107u32, viewSpan)
            }
            partStarted = this.beginOwnerTracePhase(103u32)
            focusNavigation.finishCandidateFocus(authorFocusSuperseded, projectionRefresh)
            this.endOwnerTracePhase(103u32, partStarted)
            // A participant's commit is only the Cangjie-side candidate swap;
            // it runs after, never instead of, native acceptance. Implementors
            // must keep it total. If an application callback nevertheless throws
            // here (or during focus restoration), the window is terminally
            // closed below rather than falsely rolling the accepted scene back.
            partStarted = this.beginOwnerTracePhase(104u32)
            if (let Some(value) <- participant) {
                value.commitSceneRefresh()
            }
            acceptedInput.certifySliderAfterParticipantCommit()
            promoteAcceptedSelectionGeometry(selectionObservation)
            selectionReceipts.publishAfterParticipant(candidateCommands, selectionTransfer, successor, selectionSubmission)
            candidateObserver.finishPreparationCorrelation(paintScene, frameIndex)
            this.endOwnerTracePhase(104u32, partStarted)
            acceptedInput.publishFullFrameTransfers(candidateDataTransferBindings, paintScene, frameIndex)
            // Native staging/present accepted this exact scene. Failed native
            // candidates return through `rejectParticipantCandidate`, which
            // discards the pending derived entries instead of caching failure.
            layoutPreparation.commitPass()
            modalFocus.updateAcceptedLayers(root, modalReturn: modalReturn, focusAlreadyChosen: authorFocusSuperseded,
                installedSelection: successor)
            contextMenu.retireSelectionReturn(paintScene)
            if (traceModalAcceptance) { this.traceModalReturn("accept_modal_updated",
                "candidate=${paintScene.version} atomic=${modalReturn.isSome()}") }
            // A1：关闭意图挂起时不再恢复焦点（关闭态不得绑定交互状态）。
            acceptedFocusRestoration.restore(root, paintScene, previouslySubmittedScene, focusScrollOffsets,
                declaredVersion, modalReturn, authorFocusSuperseded, traceModalAcceptance, this, readingLayoutFocus,
                focusRequests, projectionRefresh, selectionSubmission)
            acceptedInput.reconcilePointerFrame()
            syncDiagnosticOverlayAfterAcceptance()
            traceTabsCandidateScene("native_accepted", scenes.input)
            // Both complete scene swaps and interaction-only paints advance the
            // native input lease. Menu guards follow that accepted boundary even
            // when the application host deferred this window's publication.
            reconcileContextMenuAfterAcceptedScene()
            // The just-accepted frame may still be awaiting presentation. The
            // next paint attempt observes that exact drawable once and either
            // coalesces follow-up work or releases it immediately.
            firstFramePresentationGate.noteSubmittedFrame()
            return projectionFailure.completeAcceptedScene(modalReturn, localText)
        } finally {
            this.endOwnerTracePhase(106u32, phaseStarted)
        }
    }

    /// A1：交互投影的接受收尾。交互投影没有 participant/identity/layout 候选，
    /// 因此不得调用完整刷新的回滚链，只晋升自己的场景与绑定（Astra 第 1 点）。
    private func finishAcceptedInteractionPaint(paintScene!: CjguiComposableUiScene, issuedVersion!: Int64,
        dataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, nativeFrame!: UInt64,
        readbackCompleted!: UInt8, consumedRequestEpoch!: ?Int64,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None): Bool {
        let frame = Int64(nativeFrame)
        interactionStage.beginAcceptedPaint(paintScene, issuedVersion, frame)
        acceptedInput.acceptPaint(paintScene)
        promoteAcceptedSelectionGeometry(selectionObservation)
        acceptedInput.publishInteraction(paintScene, dataTransferBindings, frame, consumedRequestEpoch.isSome())
        displayEffects.publishInteractionScene(paintScene.version)
        if (consumedRequestEpoch.isSome()) { this.restageAcceptedPreviewSelectionDecoration() }
        interactionPaint.commitStagedAnimationPaint(animationDriver)
        displayEffects.recordSubmittedFrame(frame)
        this.traceViewportCommit("accepted", paintScene, scenes.previousInput.version,
            frame: if (consumedRequestEpoch.isSome()) { frame } else { displayEffects.submittedFrameIndex })
        framePublication.recordInteractionReceipt(paintScene, nativeFrame, readbackCompleted, consumedRequestEpoch)
        if (let Some(epoch) <- consumedRequestEpoch) {
            refreshState.settleAccepted(epoch)
            syncDiagnosticOverlayAfterAcceptance()
        } else {
            refreshState.settleSynchronousInteractionPaint()
        }
        reconcileContextMenuAfterAcceptedScene()
        firstFramePresentationGate.noteSubmittedFrame()
        return true
    }

    // Advance the retained native ticket. Return true to defer this turn’s next submission.
    func settlePendingPresent(): Bool {
        let tx = match (presentSettlement.pending()) {
            case Some(value) => value
            case None => return false
        }
        let result = tx.advance(sessionToken, { frameIndex =>
            lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
            applyPendingAcceptance(tx, frameIndex)
        }, { receipt =>
            let _ = projectionFailure.rollbackPendingTransaction(tx, receipt)
        })
        if (let Some(blockNewSubmission) <- presentSettlement.recordAdvance(result)) {
            sessionRetirement.resumeDiscardAfterPresent()
            return blockNewSubmission
        }
        return true
    }

    /// A1：按原提交类型执行原接受链一次。
    private func applyPendingAcceptance(tx: CjguiComposableUiPendingPresentTransaction, settledFrameIndex: UInt64): Bool {
        if (CJGUI_WINDOW_GATE_ACCEPTANCE_THROW) {
            CJGUI_WINDOW_GATE_ACCEPTANCE_THROW = false
            throw Exception("gate_injected_acceptance_exception")
        }
        if (tx.kind == 1) {
            match (tx.interactionDataTransferBindings) {
                case Some(bindings) => return finishAcceptedInteractionPaint(paintScene: tx.paintScene,
                    issuedVersion: tx.paintScene.version, dataTransferBindings: bindings, nativeFrame: settledFrameIndex,
                    readbackCompleted: 0u8, consumedRequestEpoch: Some(tx.consumedRequestEpoch), selectionObservation: tx.selectionObservation)
                case None => return false
            }
        }
        let (rootValue, commands, bindings, previous) = match (tx.fullSceneInputs()) {
            case Some(value) => value
            case None => return false
        }
        return finishAcceptedScene(root: rootValue, paintScene: tx.paintScene, previouslySubmittedScene: previous,
            participant: tx.participant, candidateCommands: commands, candidateDataTransferBindings: bindings,
            declaredVersion: tx.declaredVersion, candidateBusinessOwnerRevision: tx.candidateBusinessOwnerRevision,
            viewportResizeVersion: tx.viewportResizeVersion,
            viewportResourceCompletionVersion: tx.viewportResourceCompletionVersion,
            frameIndex: Int64(settledFrameIndex), readbackCompleted: 0u8,
            windowBackgroundToken: tx.windowBackgroundToken,
            windowBackgroundColorScheme: tx.windowBackgroundColorScheme,
            consumedRequestEpoch: tx.consumedRequestEpoch,
            selectionTransfer: tx.selectionTransfer, candidateSelection: tx.candidateSelection, selectionObservation: tx.selectionObservation, residentSource: tx.residentSource, modalReturn: tx.modalReturn)
    }

    // Input dispatch

    private func activationPrefixPending(): Bool { activationPrefixGate.pending() }

    public func pump(timeoutMs: UInt32): CjguiComposableUiWindowPumpResult {
        return pumpWithRefreshPolicy(timeoutMs, true)
    }

    // Application turns drain every window's accepted FIFO before beginning
    // any potentially expensive scene preparation. Public pump keeps its
    // synchronous refresh semantics for direct callers.
    func pumpEventsWithoutRefresh(timeoutMs: UInt32): CjguiComposableUiWindowPumpResult {
        return pumpWithRefreshPolicy(timeoutMs, false)
    }

    // A resource completion may wake an owner without any human event.
    // The retained candidate/present already owns the continuation; readiness
    // is rechecked by the same refresh/FIFO/acceptance gates when serviced.
    func hasRetainedSceneContinuation(): Bool { return eventSchedule.hasRetainedSceneContinuation() }
    func schedulingObservation(): String { return eventSchedule.schedulingObservation() }
    func hasDeferredEventWork(): Bool { return eventSchedule.hasDeferredEventWork() }

    func refreshAfterDeferredPump(afterSharedWait!: Bool = false): Bool {
        let previous = eventSchedule.enterWaitTail(afterSharedWait)
        try {
            let refreshed = refreshIfNeeded()
            if (eventSchedule.hasPaint && isWindowOpen) {
                if (refreshInteractionPaintIfNeeded()) { eventSchedule.completePaint() }
            }
            eventSchedule.finishWaitTail(refreshed)
            return refreshed
        } finally { eventSchedule.leaveWaitTail(previous) }
    }

    private func pumpWithRefreshPolicy(timeoutMs: UInt32, refreshNow: Bool): CjguiComposableUiWindowPumpResult {
        if (!isWindowOpen) {
            contextMenu.cancelRestoredCommand("window_closed")
            return result(false, false)
        }
        let blockedInput = inputReceipts.blockedBeforeDrain()
        if (blockedInput.size > 0) {
            if (closeLifecycleTrace.isEnabled() && closeRequests.deferred) {
                closeRequests.trace("stage=pump_blocked reason=${blockedInput}")
            }
            return result(isWindowOpen, false)
        }
        if (closeIntentPending || discardRetryReason.size > 0) {
            let _ = refreshIfNeeded()
            return result(isWindowOpen, false)
        }
        // Native may already have accepted the frozen candidate whose input
        // snapshot Cangjie has yet to publish. Settle it before dequeueing any
        // dependent input; an unresolved ticket keeps the original FIFO intact.
        if (presentSettlement.hasPending()) {
            let _ = settlePendingPresent()
            if (!isWindowOpen || presentSettlement.hasPending()) {
                if (closeLifecycleTrace.isEnabled() && closeRequests.deferred) { closeRequests.trace("stage=pump_blocked reason=pending_present") }
                return result(isWindowOpen, false)
            }
        }
        if (contextMenu.hasRestoredCommand() && !textSelectionTransfer.installInProgress() &&
            contextMenu.dispatchRestoredCommand(selectionRestoration, selectionReceipts.currentInstallation(), ownerHandoff)) {
            return result(isWindowOpen, true)
        }
        // Keys held since a keyboard owner write wait for the scene of that write.
        let _ = eventSchedule.releaseKeyboardHold(controller.uiSceneVersion() == projectionRevisions.acceptedUiVersion)
        internalRendererHoldKeyboard(sessionToken, eventSchedule.keyboardHoldActive)
        let drained = inputDrain.consume(timeoutMs, this)
        if (let Some(result) <- drained.terminal) { return result }
        var didApply = drained.didApply
        var requiresProjection = drained.requiresProjection
        let requiresInteractionPaint = drained.requiresInteractionPaint
        let wheelBatch = drained.wheel
        let inputLinkBatch = drained.trace
        let ownerTraceTargetApplied = drained.targetApplied
        requiresProjection = focusNavigation.finishInputFocus(requiresProjection, activationPrefixGate, contextMenu)
        if (!activationPrefixPending() && fileChoice.deliver(nativeLifetime, closeRequests)) {
            if (!isWindowOpen) { return result(false, didApply) }
            didApply = true
            requiresProjection = true
            wheelBatch.includeOtherWork()
        }
        if (requiresProjection) {
            wheelPreparation.requestAfterDrain(wheelBatch, requiresInteractionPaint, textBinding)
            inputLinkTrace.bindAccepted(ownerTraceTargetApplied, inputLinkBatch.eventCount(), refreshState.epoch,
                inputLinkBatch.requestEpochAtStart(), sessionToken)
            inputLinkTrace.tracePumpBatchTail(inputLinkBatch, refreshState, nativeLifetime, wheelBatch,
                projectionRequired: true, interactionPaint: requiresInteractionPaint, refreshNow: refreshNow)
            if (!refreshNow) {
                eventSchedule.deferEvents()
            }
            if (refreshNow) {
                let refreshed = refreshIfNeeded()
                if (!refreshed && !isWindowOpen) {
                    return result(isWindowOpen, didApply)
                }
                if (refreshed) { reconcileContextMenuAfterAcceptedScene() }
            }
        } else if (requiresInteractionPaint) {
            inputLinkTrace.tracePumpBatchTail(inputLinkBatch, refreshState, nativeLifetime, wheelBatch,
                projectionRequired: false, interactionPaint: true, refreshNow: refreshNow)
            if (refreshNow) {
                let _ = refreshInteractionPaintIfNeeded()
            } else {
                eventSchedule.deferPaint()
                eventSchedule.deferEvents()
            }
        } else {
            inputLinkTrace.tracePumpBatchTail(inputLinkBatch, refreshState, nativeLifetime, wheelBatch,
                projectionRequired: false, interactionPaint: false, refreshNow: refreshNow)
        }
        // The FIFO is drained for this turn. Only now is it safe to roll a
        // refused range edit's proxy back: every queued delta has been judged
        // against the accepted value, and no later event is pending.
        let recoveryStarted = ownerTurns.ownerPhaseStarted()
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 309u32, 0u32, 0u32, 0u64, UInt64.Max)
        proxyRestoration.recover(this)
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 310u32, 0u32, 0u32, 0u64, UInt64.Max)
        ownerTurns.traceOwnerPhase("pump_refused_proxy_recovery", recoveryStarted)
        if (closeRequests.deferred && isWindowOpen) {
            if (closeRequests.recheckDeferredDecision()) { requestRefresh() }
            if (closeRequests.deferred) { close() }
        }
        // A rejected key still makes this a mixed batch. Leave further work to
        // normal FIFO scheduling when the drain stopped before its boundary.
        if (wheelBatch.mayResumeWheelEnd(requiresProjection, requiresInteractionPaint)) {
            resumeWheelEndRefresh(wheelBatch)
        }
        return result(isWindowOpen, didApply)
    }

    private func resumeWheelEndRefresh(requests: CjguiWindowWheelBatch): Unit {
        if (!isWindowOpen || !refreshState.requested || activationPrefixPending() || closeStopsNewOwnerWork() ||
            closeRequests.deferred || closeRequests.hostDecisionPending || hasRetainedSceneContinuation() ||
            textSelectionTransfer.installedRangeSettlement().isSome() || eventSchedule.hasPaint) { return }
        scrollState.resumeWheelEndRefresh(requests, refreshState.epoch,
            controller, textBinding.nativeEpoch,
            instanceToken, sessionToken, scenes.input.version, ownerTurnBudget,
            inputLinkTrace, nativeLifetime)
    }

    private func result(open: Bool, didApply: Bool): CjguiComposableUiWindowPumpResult {
        return eventSchedule.completeInput(open, didApply, selectionSubmission)
    }

    private func pointerContext(): CjguiWindowPointerContext { return pointerAccess }

    // Accepted scene and diagnostics

    /// The renderer's latest confirmed scene, frame and presentation time.
    /// This only reads a display receipt and does not accept a new scene.
    public func currentConfirmedPresentation(): ?(Int64, Int64, UInt64) {
        return if (isWindowOpen) { cjguiCurrentConfirmedPresentation(sessionToken) } else { None }
    }

    public func probeImageTexture(nodeId: Int64): String { return nativeSurface.probeImageTexture(nodeId) }
    public func nativeStatus(): Int32 { return lastNativeStatus }
    public func displayedSceneVersion(): Int64 { return scenes.rendered.version }

    /// Read the accepted display text for a semantic ID, including button labels. A missing node returns None.
    public func acceptedNodeText(semanticId: String): ?String {
        return cjguiAcceptedNodeText(isWindowOpen, scenes.rendered, semanticId)
    }

    /// Dump the window’s committed nodes with semantic identity, operation, resource, role and layout geometry.
    public func acceptedSceneDump(): String { return cjguiAcceptedSceneDump(isWindowOpen, scenes.rendered) }
    /// The historical debug representation for direct legacy callers.
    public func uiStructureDump(): String { return acceptedSceneDump() }

    /// Capture typed facts from the adopted scene on the owning thread.
    public func uiStructureSnapshot(maxNodes: Int64): ?CjguiSharedOperationUiStructureSnapshot {
        return cjguiUiStructureSnapshot(isWindowOpen, scenes.rendered, maxNodes)
    }

    /// Read the committed value for this semantic ID, including the displayed content of an editable control.
    public func acceptedNodeValue(semanticId: String): ?String {
        return cjguiAcceptedNodeValue(isWindowOpen, scenes.rendered, semanticId)
    }

    /// Read the committed layout bounds for this semantic ID. A missing node returns None.
    public func acceptedNodeBounds(semanticId: String): ?CjguiComposableUiRect {
        return cjguiAcceptedNodeBounds(isWindowOpen, scenes.rendered, semanticId)
    }

    /// Exact logical-point presentation bounds of an accepted semantic node.
    /// `acceptedNodeBounds` remains the integer layout rectangle.
    public func acceptedNodeVisualBounds(semanticId: String): ?CjguiComposableUiVisualRect {
        return cjguiAcceptedNodeVisualBounds(isWindowOpen, scenes.rendered, semanticId)
    }

    /// Number of nodes in the accepted scene, or zero before the first acceptance.
    public func acceptedNodeCount(): Int64 { return cjguiAcceptedNodeCount(isWindowOpen, scenes.rendered) }

    private func syncDiagnosticOverlayAfterAcceptance() {
        diagnostics.syncOverlayAfterAcceptance(sessionToken, isWindowOpen, windowSessionIdentity, scenes.rendered)
    }

    /// Toggle an independent developer paint layer. It never changes a scene,
    /// owner, hit target, focus target or AX tree and never requests Metal work.
    public func setDiagnosticOverlay(options: CjguiComposableUiDiagnosticOverlayOptions): Bool {
        return diagnostics.setOverlay(sessionToken, isWindowOpen, windowSessionIdentity, scenes.rendered, options)
    }

    /// Clear only this developer tool's layer. No business or focus mutation.
    public func clearDiagnosticOverlay(ownerKey: String): Bool {
        return diagnostics.clearOverlay(sessionToken, isWindowOpen, windowSessionIdentity, scenes.rendered, ownerKey)
    }

    /// Configured collection gates, not the availability of any last sample.
    /// First: workload. Second: timing. Pure read, including when disabled.
    public func diagnosticCollectionSettings(): (Bool, Bool) { return diagnostics.settings() }

    /// Publish bounded refresh and session work counters. Disabled reads report −1 and status “disabled”.
    public func setWorkloadDiagnostics(enabled: Bool): Bool {
        return diagnostics.configureWorkload(nativeLifetime, ownerTurns, enabled)
    }

    /// Experimental. Enable monotonic timings for this native window. Disabled timings report −1 or unavailable.
    public func setTimingDiagnostics(enabled: Bool): Bool {
        return diagnostics.configureTiming(nativeLifetime, ownerTurns, enabled)
    }

    private func diagnosticTimerStart(): ?MonoTime {
        if (!diagnostics.timingEnabled()) { return None }
        return Some(MonoTime.now())
    }

    /// -1 keeps "not measured" distinct from a real zero-duration phase.
    private func diagnosticElapsedNanoseconds(started: ?MonoTime): Int64 {
        if (let Some(begin) <- started) {
            let value = (MonoTime.now() - begin).toNanoseconds()
            return if (value < 0) { 0 } else { value }
        }
        return -1
    }

    /// Diagnostic hooks used by the product's opt-in owner trace. Native
    /// session tokens stay owned by this window.
    public func beginOwnerTraceTurn(turn: Int64): UInt64 { return ownerTurns.beginOwnerTraceTurn(turn) }

    public func endOwnerTraceTurn(turn: Int64, span: UInt64): Unit {
        return ownerTurns.endOwnerTraceTurn(turn, span)
    }

    /// Experimental diagnostic boundary. Fixed native storage only; this
    /// does not change the budget or ask for a managed thread identity.
    public func recordOwnerTraceBoundary(turn: Int64, phase: UInt32): Unit {
        return ownerTurns.recordOwnerTraceBoundary(turn, phase)
    }

    public func exportOwnerTrace(): Unit { cjguiOwnerTraceExport() }

    /// Experimental diagnostic identity of the current pointer callback. An empty value means unknown.
    public func consumedPointerTraceIdentity(expectedEventKind: Int64): String {
        return ownerTurns.consumedPointerTraceIdentity(expectedEventKind)
    }

    public func recordOwnerTraceLegacyPhase(phase: UInt32, startedNs: UInt64): Unit {
        return ownerTurns.recordOwnerTraceLegacyPhase(phase, startedNs)
    }

    public func beginOwnerTracePhase(phase: UInt32, request!: UInt64 = 0u64): UInt64 {
        return ownerTurns.beginOwnerTracePhase(phase, request: request)
    }

    public func endOwnerTracePhase(phase: UInt32, span: UInt64, request!: UInt64 = 0u64): Unit {
        return ownerTurns.endOwnerTracePhase(phase, span, request: request)
    }

    /// Stores the attempt's deltas at its accept or reject terminal. It is a
    /// no-op when observation is disabled or the attempt never captured a base.
    private func finalizeWorkloadAttempt(result: String, acceptedScene!: Int64 = -1,
        acceptedFrame!: Int64 = -1): Unit {
        diagnostics.finalizeWorkloadAttempt(sessionToken, result, acceptedScene, acceptedFrame,
            ownerTurns, scenes, passMetrics)
    }

    /// Bounded location detail for the last rejected candidate layout. Acceptance clears it.
    public func lastCandidateLayoutDiagnostic(): String { return diagnostics.candidateLayoutIssue() }

    /// Read a bounded page of the accepted scene. Keep the window identity and accepted version fixed across pages.
    public func diagnosticSnapshot(startIndex!: Int64 = 0, maximumNodes!: Int64 = 128,
        expectedSessionIdentity!: String = "", expectedAcceptedSceneVersion!: Int64 = -1,
        includeNonVisible!: Bool = false): CjguiComposableUiDiagnosticSnapshot {
        return diagnosticSnapshotImpl(startIndex, maximumNodes, expectedSessionIdentity, expectedAcceptedSceneVersion,
            false, includeNonVisible: includeNonVisible)
    }

    /// Experimental macOS text-layout read for a limited, ellipsizing TEXT node. Supply the snapshot’s session and scene.
    public func diagnosticTextLayout(node: CjguiComposableUiDiagnosticNode, expectedSessionIdentity: String,
        expectedAcceptedSceneVersion: Int64): CjguiComposableUiDiagnosticTextLayout {
        return diagnostics.diagnosticTextLayout(sessionToken, isWindowOpen, windowSessionIdentity,
            scenes.rendered.version, scenes.input.version, node, expectedSessionIdentity, expectedAcceptedSceneVersion)
    }

    /// Page accepted command declarations and targets. Scene, session and publication checks detect stale reads.
    /// Closed windows report closed. Reading a declaration never executes it.
    public func diagnosticCommandSnapshot(maximumCommands!: Int64 = 64, startIndex!: Int64 = 0,
        expectedPublicationRevision!: Int64 = -1): CjguiComposableUiCommandDiagnosticSnapshot {
        return diagnostics.commandSnapshot(nativeLifetime, scenes, commandState,
            maximumCommands, startIndex, expectedPublicationRevision)
    }

    /// Experimental. Read previously published macOS scalars. An absent publication is pending. Identity mismatch fails closed.
    /// The accepted, submitted and completed frame observations are independent.
    public func diagnosticScalarSnapshot(expectedSessionIdentity!: String = "",
        expectedAcceptedSceneVersion!: Int64 = -1): CjguiComposableUiDiagnosticSnapshot {
        return diagnosticSnapshotImpl(0, 1, expectedSessionIdentity, expectedAcceptedSceneVersion, true)
    }

    private func diagnosticSnapshotImpl(startIndex: Int64, maximumNodes: Int64, expectedSessionIdentity: String,
        expectedAcceptedSceneVersion: Int64, scalarOnly: Bool,
        includeNonVisible!: Bool = false): CjguiComposableUiDiagnosticSnapshot {
        return diagnostics.snapshotWindow(nativeLifetime, ownerTurns, scenes, frameObservation, displayEffects,
            passMetrics, inputFeedback, startIndex, maximumNodes, expectedSessionIdentity, expectedAcceptedSceneVersion,
            scalarOnly, includeNonVisible)
    }

    /// Read a TEXT value in the accepted input scene for this node and resource.
    public func inputSceneNodeValue(nodeId: Int64, resourceId: Int64): ?String {
        if (!isWindowOpen) { return None }
        return scenes.inputSceneNodeValue(nodeId, resourceId)
    }

    /// Accepted input scene version used to validate text presentation and proxy selection.
    public func inputSceneVersion(): Int64 { return scenes.input.version }

    public func acceptedSceneNodes(): ArrayList<CjguiComposableUiLayoutNode> {
        return cjguiAcceptedSceneNodes(isWindowOpen, scenes.rendered)
    }

    public func windowProjection(): CjguiSharedOperationWindowProjection {
        return frameObservation.windowProjection()
    }

    /// Read published completion and interaction scalars without traversing scenes or requesting a frame.
    public func windowProgress(): CjguiSharedOperationWindowProgress {
        return frameObservation.windowProgress()
    }


    // Bounded, opt-in scalar observation only. A virtual list exposes its
    // current mutable offset, not a separate accepted-offset receipt.
    private func traceFocusScrollLine(stage: String, details: String): Unit {
        focusScrollTrace.traceFocusScrollLine(stage, details, windowSessionIdentity, sessionToken,
            cjguiFocusScrollTurnIdentity(ownerTurnBudget), refreshState.epoch)
    }

    private func traceViewportCommit(phase: String, scene: CjguiComposableUiScene, basis: Int64, frame!: Int64 = -1): Unit {
        focusScrollTrace.traceViewportCommit(phase, scene, basis, frame, windowSessionIdentity, sessionToken,
            geometryLayoutVersion, projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    private func traceFocusScrollScene(stage: String, scene: CjguiComposableUiScene,
        root: CjguiComposableUiNode): Unit {
        focusScrollTrace.traceFocusScrollScene(stage, scene, root, windowSessionIdentity, sessionToken,
            cjguiFocusScrollTurnIdentity(ownerTurnBudget), refreshState.epoch, projectedFocus.nodeId, projectedFocus.resourceId,
            projectedFocus.nodeKind)
    }

    private func traceTabsCandidateScene(phase: String, scene: CjguiComposableUiScene): Unit {
        if (!diagnostics.sceneWriteTraceEnabled()) { return }
        diagnostics.traceTabsCandidateScene(phase, scene, scenes.input, pressState, acceptedSemanticBindings)
    }

    /// 最近一次因非法效果被拒的声明路径（`/shadow` 或 `/gradient`）；空串 = 无。
    public func lastRefusedEffectPath(): String { return projectionFailure.refusedEffectPath }

    // Commands and file transfer

    /// Experimental (additive_only). Run the system directory chooser on the
    /// owner thread. Returns the selected absolute path or an empty string.
    public func chooseDirectory(): String {
        return match (chooseDirectoryResult()) {
            case CjguiDirectoryChoice.Selected(path) => path
            case _ => ""
        }
    }

    /// Experimental (additive_only). Keep a cancelled choice distinct from a
    /// platform failure so the caller can offer another way to enter a path.
    public func chooseDirectoryResult(): CjguiDirectoryChoice {
        return fileChoice.chooseDirectory(nativeLifetime)
    }

    /// Experimental macOS owner-thread Open sheet. The pump delivers the result once. Closing first discards the pending callback.
    public func beginFileChoice(onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        return fileChoice.begin(nativeLifetime, closeRequests, None, "", onCompleted)
    }

    /// Experimental macOS Save sheet. It shares the Open slot. The consumer owns writing and destination policy.
    public func beginSaveFileChoice(suggestedName: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        return fileChoice.begin(nativeLifetime, closeRequests, Some(suggestedName), "", onCompleted)
    }

    /// An absolute initial directory sets the starting location only.
    public func beginSaveFileChoice(suggestedName: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit, initialDirectory!: String): CjguiFileChoiceStart {
        return fileChoice.begin(nativeLifetime, closeRequests, Some(suggestedName), initialDirectory, onCompleted)
    }

    /// Experimental. Clear the system pasteboard and write one UTF-8 string.
    public func copyToPasteboard(text: String): Bool { return internalRendererCopyToPasteboard(text) }

    public func declareCommand(command: CjguiComposableUiCommand): Bool {
        return commandState.declareCommand(command)
    }

    /// Replace declarations atomically against the accepted scene. Rejection retains the previous bindings.
    public func replaceCommands(commands: ArrayList<CjguiComposableUiCommand>): Bool {
        return commandState.replaceCommands(commands)
    }

    /// Removing a component's declaration is explicit and bounded; a later
    /// mount can use the same business vocabulary only by declaring again.
    public func revokeCommand(commandId: String): Bool { return commandState.revokeCommand(commandId) }

    /// Legacy convenience for the original document commands. It remains a
    /// declaration layer, not a native save/undo/redo callback contract.
    public func bindCommand(command: String, nodeId: Int64): Bool {
        return commandState.bindCommand(command, nodeId)
    }

    /// Invoke an accepted command through its bound scope, target and controller.
    public func invokeCommand(commandId: String): Bool {
        if (!isWindowOpen) { return false }
        return finishCommandDispatch(commandState.applyAcceptedCommand(commandId, true, candidateCancellation,
            focusPublication), false)
    }

    /// Dispatch an encoded shortcut using the accepted focus scope, text intent and target used by native key input.
    public func invokeShortcut(shortcut: String): Bool {
        if (!isWindowOpen) { return false }
        return finishCommandDispatch(commandState.applyAcceptedCommand(shortcut, false, candidateCancellation,
            focusPublication), false)
    }

    /// Bind a pointer menu to the unchanged source selection present at publication.
    /// The consumer must resolve the hit inside that selection before calling this
    /// from the matching request handler. Use the returned node for focus return
    /// when building the layer. The pointer still supplies its screen position.
    public func preserveContextMenuTextSelection(requestId: Int64): ?Int64 {
        return contextMenu.preserveContextMenuTextSelection(requestId)
    }

    /// Declare against this accepted request, selection and target. WindowCommand rechecks the live window binding.
    /// RequestLocal uses the command declared for this menu request.
    public func declareContextMenuCommand(requestId: Int64, command: CjguiComposableUiCommand,
        source!: CjguiContextMenuCommandSource = CjguiContextMenuCommandSource.RequestLocal): Bool {
        return contextMenu.declareContextMenuCommand(requestId, command, source: source)
    }

    public func invokeContextMenuCommand(requestId: Int64, commandId: String): Bool {
        return finishCommandDispatch(contextMenu.dispatchInvocation(requestId, commandId, selectionRestoration,
            focusPublication, modalReturns), true)
    }

    /// Register a menu row whose command works on the actual returning source selection.
    public func declareRestoredContextMenuCommand(requestId: Int64, command: CjguiComposableUiCommand,
        rowId: Int64): Bool {
        return rowId > 0 && contextMenu.declareContextMenuCommand(requestId, command, returnRowId: rowId)
    }

    /// Register from the menu row's activation dispatch. The input batch
    /// publishes its closure before the action's own selection restore.
    public func invokeRestoredContextMenuCommand(requestId: Int64, commandId: String,
        dismiss: () -> Unit, apply: () -> Bool): Bool {
        return contextMenu.registerRestoredInvocation(requestId, commandId,
            selectionRestoration, dismiss, apply).isSome()
    }

    private func finishCommandDispatch(answer: ?CjguiComposableUiDispatchResult, reconcileMenu: Bool): Bool {
        let dispatch = match (answer) { case Some(value) => value; case None => return false }
        if (dispatch.shouldClose) {
            close()
        } else {
            requestRefresh()
            if (refreshIfNeeded() && reconcileMenu) { reconcileContextMenuAfterAcceptedScene() }
        }
        return dispatch.didApply
    }

    /// Stage only scalar menu projection data. Native copies every string,
    /// owns no action callback, and promotes the staged values with the scene
    /// transaction (or by this explicit state-only commit).
    func dataTransferBindingsFor(scene: CjguiComposableUiScene): ?ArrayList<CjguiComposableUiDataTransferBinding> {
        return dataTransferState.bindingsFor(scene, controller)
    }

    public func transferReceipt(sessionIdentity: String, eventId: UInt64): CjguiComposableUiTransferReceiptLookup {
        return transferLedger.transferReceipt(sessionIdentity, eventId)
    }

    public func transferReceiptChanges(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiComposableUiTransferReceiptChanges {
        return transferLedger.transferReceiptChanges(sessionIdentity, afterRevision, maximum)
    }

    public func transferReceiptPage(sessionIdentity: String, eventId: UInt64):
        CjguiSharedOperationTransferReceiptPage {
        return transferLedger.transferReceiptPage(sessionIdentity, eventId)
    }

    public func transferReceiptChangesPage(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiSharedOperationTransferReceiptPage {
        return transferLedger.transferReceiptChangesPage(sessionIdentity, afterRevision, maximum)
    }

    func beginTransferReceipt(sessionIdentity: String, eventId: UInt64,
        deliveryOrdinal: UInt64, eventKind: Int64,
        node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64, sourceKind: String,
        expectedOwnerVersion: Int64, state: String, format!: String = "image/png"): String {
        return transferLedger.beginTransferReceipt(windowSessionIdentity, sessionIdentity, eventId, deliveryOrdinal,
            eventKind, node, bindingEpoch, sourceKind, expectedOwnerVersion, state, format: format)
    }

    func settleTransferReceipt(sessionIdentity: String, eventId: UInt64,
        state: String, reason: String,
        digest: String, ownerResult: ?CjguiSharedOperationTransferResult): Unit {
        transferLedger.settleTransferReceipt(windowSessionIdentity, isWindowOpen, sessionIdentity, eventId,
            state, reason, digest, ownerResult)
    }

    func settleTransferSceneReceipts(bindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        sceneVersion: Int64, frameIndex: Int64): Unit {
        transferLedger.settleTransferSceneReceipts(windowSessionIdentity, bindings, sceneVersion, frameIndex)
    }

    /// Accepted command publication revision. It advances even when bindings change within the same scene.
    public func commandPublicationRevision(): Int64 { return commandState.publicationRevision() }

    /// Open the ordinary context-menu request for the accepted focused node using its current selection and scope.
    public func requestContextMenuForFocusedNode(): Bool {
        return contextMenu.requestContextMenuForFocusedNode()
    }

    func testContextOwnerHandoff(): CjguiWindowOwnerHandoff { return ownerHandoff }

    private func reconcileContextMenuAfterAcceptedScene(): Unit {
        contextMenu.reconcile(selectionRestoration, installedCompletion: { => selectionReceipts.currentInstallation() })
    }

    // Animation and platform appearance

    /// Animate accepted paint opacity at the supplied monotonic time. Retarget from the current visual value.
    /// An optional accepted token guards asynchronous requests against rebinding.
    public func animateNodeOpacity(identityKey: String, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        return applyMotion(motionCoordinator.animateNodeOpacity(identityKey, targetOpacity, spec, atTime, acceptedToken)).applied
    }

    /// 以窗口已接受的节点引用（手工 node id 或 scoped 身份）绑定同一动效。
    public func animateNodeOpacity(reference: CjguiComposableUiNodeReference, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime): Bool {
        return applyMotion(motionCoordinator.animateNodeOpacity(reference, targetOpacity, spec, atTime)).applied
    }

    /// Animate the accepted isolated group’s opacity once over its flattened subtree.
    public func animateEffectGroupOpacity(identityKey: String, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        return applyMotion(motionCoordinator.animateEffectGroupOpacity(identityKey, targetOpacity, spec, atTime, acceptedToken)).applied
    }

    /// Experimental. Replace local post-layout translation in logical points. An accepted token guards against rebinding.
    public func animateNodeTranslation(identityKey: String, targetX: Float64, targetY: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        return applyMotion(motionCoordinator.animateNodeTranslation(identityKey, targetX, targetY, spec, atTime, acceptedToken)).applied
    }

    /// Experimental. Validate all accepted targets, then apply the translations together in one frame.
    public func animateNodeTranslations(requests: Array<CjguiComposableUiTranslationRequest>,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(),
        atTime!: MonoTime): Int64 {
        return applyMotion(motionCoordinator.animateNodeTranslations(requests, spec, atTime)).count
    }

    public func animateNodeTranslation(reference: CjguiComposableUiNodeReference, targetX: Float64,
        targetY: Float64, spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(),
        atTime!: MonoTime): Bool {
        return applyMotion(motionCoordinator.animateNodeTranslation(reference, targetX, targetY, spec, atTime)).applied
    }

    /// Stop at the last accepted location. Clearing instead restores the
    /// accepted declaration's translation on the next picture.
    public func stopNodeTranslationAnimation(identityKey: String, atTime!: MonoTime): Bool {
        return applyMotion(motionCoordinator.stopNodeTranslation(identityKey, atTime)).applied
    }

    public func cancelNodeTranslationAnimation(identityKey: String): Bool {
        return applyMotion(motionCoordinator.cancelNodeTranslation(identityKey)).applied
    }

    /// Experimental. Restore declared opacity and translation. Return the number of distinct bound targets changed.
    public func cancelNodeMotion(identities: Array<String>): Int64 {
        return applyMotion(motionCoordinator.cancelNodeMotion(identities)).count
    }

    public func animatedNodeTranslation(identityKey: String): ?CjguiComposableUiPositionStatus {
        return motionCoordinator.animatedNodeTranslation(identityKey)
    }

    /// Opt one accepted translation owner into the press-during-motion
    /// handoff. While that owner's translation animation is active, a
    /// stationary press on a participating visible descendant docks the owner
    /// at its displayed offset and keeps the ordinary press lease continuous
    /// across the bounded correction. The callback runs synchronously at
    /// press-down: record policy state only; do not project, dispatch or mutate
    /// the controller from it.
    public func registerPressMotionContainer(identityKey: String,
        acceptsTarget!: (CjguiComposableUiLayoutNode) -> Bool = { _ => true },
        onDock!: (CjguiComposableUiPressMotionDock) -> Unit = { _ => () }): Bool {
        return pressMotion.register(identityKey, acceptsTarget, onDock)
    }

    public func unregisterPressMotionContainer(identityKey: String): Bool {
        return pressMotion.unregister(identityKey)
    }

    /// True when this wheel delta may move the registered owner. The docked
    /// gesture keeps owning its remaining momentum: such deltas are reported
    /// false and the caller must consume them without moving content. A wheel
    /// that begins a new gesture (or a phase-less legacy wheel) resets the
    /// suppression and is admitted.
    public func pressMotionAdmitsWheel(identityKey: String,
        delta: CjguiComposableUiWheelDelta): Bool {
        return pressMotion.admitsWheel(identityKey, delta)
    }

    /// Explicitly end momentum suppression for one owner, for a new drag or
    /// other gesture the wheel phases cannot identify. Returns true when a
    /// suppression existed.
    public func resetPressMotionMomentum(identityKey: String): Bool {
        return pressMotion.resetMomentum(identityKey)
    }

    /// The most recent dock receipt, or `None` before any handoff. The dock
    /// callback already received the same immutable facts.
    public func lastPressMotionDock(): ?CjguiComposableUiPressMotionDock {
        return pressMotion.lastDock()
    }

    /// Experimental. Stage the translation compensation ticket on the current full candidate. Rejection discards it.
    public func stageNodeTranslationOriginRebase(ticket: CjguiComposableUiPositionOriginTicket,
        compensationX: Float64, compensationY: Float64): String {
        return motionCoordinator.stageNodeTranslationOriginRebase(ticket, compensationX, compensationY)
    }

    /// Expose a position-motion capability for this expressly selected accepted identity.
    public func exposeAcceptedPositionMotionTarget(identityKey: String): Bool {
        return motionCoordinator.exposeAcceptedPositionMotionTarget(identityKey)
    }

    public func positionMotionTargets(): ArrayList<Int64> { return motionCoordinator.positionMotionTargets() }

    public func positionMotionRead(nodeId: Int64): ?CjguiSharedOperationPositionMotionFact {
        return motionCoordinator.positionMotionRead(nodeId)
    }

    public func positionMotionSet(nodeId: Int64, casToken: String, x: Float64, y: Float64,
        motionReference: String): CjguiSharedOperationPositionMotionDecision {
        return finishPositionMotion(nodeId, motionCoordinator.preparePositionSet(nodeId, casToken, x, y, motionReference))
    }

    public func positionMotionClear(nodeId: Int64, casToken: String): CjguiSharedOperationPositionMotionDecision {
        return finishPositionMotion(nodeId, motionCoordinator.preparePositionClear(nodeId, casToken))
    }

    /// 取消一个身份上的动效，恢复该节点为它的 accepted 样式 paint。返回真表示
    /// 确有绑定被取消。
    public func cancelNodeOpacityAnimation(identityKey: String): Bool {
        if (!animationDriver.cancel(identityKey)) {
            return false
        }
        let _ = presentAnimationValueOrKeepPending()
        return true
    }

    /// Cancel the accepted effect group channel and restore its accepted opacity.
    public func cancelEffectGroupOpacityAnimation(identityKey: String): Bool {
        if (!animationDriver.cancelEffectGroupOpacity(identityKey)) { return false }
        let _ = refreshInteractionPaintIfNeeded()
        return true
    }

    /// Advance visible paint at the given time. Return whether active motion or an unsubmitted final value needs another tick.
    public func advanceAnimations(atTime!: MonoTime): Bool {
        return advanceAnimationsAtMs(motionClock.animationNowMs(atTime))
    }

    /// 以显式毫秒时间推进所有通道。生产入口用单调时钟换算的毫秒；确定性测试
    /// 直接用固定毫秒序列驱动同一条路径，不依赖真实时钟。
    private func advanceAnimationsAtMs(nowMs: Float64): Bool {
        match (motionClock.advance(nowMs)) {
            case CjguiWindowAnimationAdvance.Stopped(needsTick) => return needsTick
            case CjguiWindowAnimationAdvance.Advanced(sample) =>
                if (sample.needsPresent) { let _ = presentAnimationValueOrKeepPending() }
                return motionClock.finishTick(nowMs, sample)
        }
    }

    /// 调度是否需要为本窗申请下一次动画机会：有活动通道，或有未提交的终值。
    /// 暂停或窗口关闭时为假，宿主不再按动画帧预算唤醒本窗。
    public func needsAnimationTick(): Bool {
        return isWindowOpen && !this.closeStopsNewOwnerWork() && animationDriver.needsTick()
    }

    /// 提交一次动效视觉投影。成功清除驱动的未提交标记；失败则保留，使后续帧
    /// （needsAnimationTick 仍为真）可靠重试，并保持上次有效画面。
    private func presentAnimationValueOrKeepPending(): Bool {
        return motionCoordinator.canPresent() && refreshInteractionPaintIfNeeded()
    }

    private func applyMotion(outcome: CjguiWindowMotionOutcome): CjguiWindowMotionOutcome {
        if (outcome.needsPresent) { let _ = presentAnimationValueOrKeepPending() }
        return outcome
    }

    private func finishPositionMotion(nodeId: Int64, mutation: CjguiWindowPositionMutation): CjguiSharedOperationPositionMotionDecision {
        match (mutation) {
            case CjguiWindowPositionMutation.Refused(reason) => return reason
            case CjguiWindowPositionMutation.Set(change, previous) =>
                if (!applyMotion(change).applied) { return CjguiSharedOperationPositionMotionDecision(false, "invalid_target_geometry", previous) }
                return CjguiSharedOperationPositionMotionDecision(true, "none", motionCoordinator.positionMotionRead(nodeId))
            case CjguiWindowPositionMutation.Clear(change, previous) =>
                return motionCoordinator.clearedPosition(nodeId, applyMotion(change), previous)
        }
    }

    /// accepted 场景成功切换后立即清理退役绑定：动画已停止（没有活动帧）时被
    /// 移除的节点也必须在这一刻释放，否则绑定会长期残留并占用绑定上限。只有
    /// 确有条目时才构造身份表，静止且无绑定时零成本。
    ///
    /// 该 accepted scene（paintScene）本身已按当前乘子投影并由 native 受理，因此
    /// 无论是否仍有绑定，此前的"未提交终值"都已经被这个 scene 表达：在这里确认
    /// pending，避免"暂停中接受换绑/终值已随普通 scene 提交"之后恢复出无意义的
    /// 动画 tick。候选被拒不会走到本函数，pending 因而在拒绝路径上被保留。

    public func hasActiveAnimations(): Bool { return animationDriver.hasActive() }
    public func activeAnimationCount(): Int64 { return animationDriver.activeCount() }
    public func animationBindingCount(): Int64 { return animationDriver.boundCount() }

    /// 当前呈现的 paint alpha 乘子（已夹在 [0,1]）；未绑定时为 None。
    public func animatedNodeOpacity(identityKey: String): ?Float64 {
        return animationDriver.presentedFor(identityKey)
    }

    /// 动画目标 alpha；未绑定时为 None。它与 accepted 样式目标、业务目标分开
    /// 归属，外部只读这一事实，不需要每帧广播。
    public func animatedNodeOpacityTarget(identityKey: String): ?Float64 {
        return animationDriver.targetFor(identityKey)
    }

    public func animatedEffectGroupOpacity(identityKey: String): ?Float64 {
        return animationDriver.effectGroupOpacityPresented(identityKey)
    }

    public func animatedEffectGroupOpacityTarget(identityKey: String): ?Float64 {
        return animationDriver.effectGroupOpacityTarget(identityKey)
    }

    /// Read the accepted interaction-color channel through this window's
    /// binding generation. A retired or candidate-only identity has no value.
    public func interactionPaintPresented(identityKey: String): ?CjguiComposableUiPaintColorSet {
        return motionCoordinator.interactionPaintPresented(identityKey)
    }

    public func interactionPaintTarget(identityKey: String): ?CjguiComposableUiPaintColorSet {
        return motionCoordinator.interactionPaintTarget(identityKey)
    }

    public func interactionPaintActive(identityKey: String): Bool {
        return motionCoordinator.interactionPaintActive(identityKey)
    }

    /// 暂停/恢复本窗动效。暂停不推进也不申请帧；恢复用显式时间继续。
    public func setAnimationsPaused(paused: Bool): Unit { animationDriver.setPaused(paused) }
    public func animationsPaused(): Bool { return animationDriver.isPaused() }
    /// 接入 macOS“减少动态效果”偏好。开启时已有活动动画立即确定收敛；返回
    /// 真表示偏好状态发生变化。
    public func setReduceMotionEnabled(enabled: Bool): Bool { return animationDriver.setReduceMotion(enabled) }
    public func reduceMotionEnabled(): Bool { return animationDriver.reduceMotion() }

    func authoritativeReduceMotion(): Bool {
        var seq: UInt64 = 0
        var value: Int32 = 0
        let _ = unsafe { cjgui_internal_renderer_observed_reduce_motion(inout seq, inout value) }
        if (let Some(reduce) <- platformAppearance.observeReduceMotion(seq, value)) { return reduce }
        return CjguiComposableUiPlatformFacts.reduceMotionEnabled()
    }

    /// Deliver active and terminal animation ticks while this window is open and running. Closing it clears the handler.
    public func setMotionTickHandler(handler: ?(Float64) -> Unit): Unit {
        motionClock.setMotionTickHandler(handler)
    }

    /// Offer a platform palette. Its controller notification waits for any earlier native presentation ticket.
    public func offerPlatformColorScheme(scheme: CjguiComposableUiColorScheme): Bool {
        if (!platformAppearance.offerColorScheme(scheme)) { return false }
        return platformAppearance.deliverPendingColorScheme(presentSettlement, controller, windowBackground, projectionRefresh)
    }

    /// Sample the system accent on the AppKit turn. Conversion failure preserves the last good sRGB8 value.
    public func observeSystemAccent(): Bool {
        let action = platformAppearance.observeSystemAccent(presentSettlement.hasPending(), controller)
        if (action.needsRefresh) { requestRefresh() }
        return action.changed
    }

    /// Deterministic platform-source seam for controlled tests and alternate
    /// hosts. Native reports -1 for unavailable and 0x1000000|RRGGBB otherwise.
    public func observeAccentPacked(packed: Int64): Bool {
        let action = platformAppearance.observeAccentPacked(packed, presentSettlement.hasPending(), controller)
        if (action.needsRefresh) { requestRefresh() }
        return action.changed
    }

    public func selectAccentPreference(token: String): Bool {
        let action = platformAppearance.selectAccentPreference(token, presentSettlement.hasPending(), controller)
        if (action.needsRefresh) { requestRefresh() }
        return action.changed
    }

    public func platformAccentStatus(): CjguiComposableUiPlatformAccentStatus {
        return platformAppearance.accentStatus()
    }

    /// Read the window-issued binding token for an async animation request. Rebinding invalidates the old token.
    public func acceptedAnimationBindingToken(identityKey: String): ?CjguiComposableUiAnimationBinding {
        return interactionPaint.acceptedBinding(identityKey)
    }

    // Focus, scroll and layout

    /// The accepted rect of a scene node as (x, y, width, height).
    public func nodeRect(nodeId: Int64): ?(Int64, Int64, Int64, Int64) {
        return cjguiWindowNodeRect(sessionToken, nodeId)
    }

    /// Drawable content bounds in logical points, excluding window chrome. A closed or unavailable viewport returns None.
    public func contentBounds(): ?CjguiComposableUiRect { return nativeSurface.contentBounds() }

    /// The window's on-screen frame as (x, y, width, height) with a top-left
    /// origin, so a caller can place a synthetic pointer at a scene point.
    public func windowScreenFrame(): ?(Int64, Int64, Int64, Int64) {
        return cjguiWindowScreenFrame(sessionToken)
    }

    /// Experimental value-only bookmark for a modal's existing restore anchor.
    /// The accepted layer mechanism retains selection and restores this target.
    public func focusedNodeReference(): ?CjguiComposableUiNodeReference {
        return focusPublication.focusedNodeReference()
    }

    /// Experimental return target for the current text editor, including an adopted presentation surface.
    public func editingFocusReference(): ?CjguiComposableUiNodeReference {
        return focusPublication.editingFocusReference()
    }

    func hasAcceptedLayer(layerId: String): Bool { return layerFocus.hasAcceptedLayer(layerId) }

    /// Experimental. Read the accepted owned editor’s viewport in logical points. An unavailable view returns None.
    public func ownedMultilineViewport(nodeId: Int64): ?CjguiOwnedMultilineViewport {
        return detachedSourceReading.ownedMultilineViewport(nodeId)
    }

    /// Experimental. Scroll the same accepted multiline control while preserving its model and selection.
    public func scrollOwnedMultilineViewport(viewport: CjguiOwnedMultilineViewport, offset: Float64): Bool {
        return detachedSourceReading.scrollOwnedMultilineViewport(viewport, offset)
    }

    /// Experimental macOS. Read the source byte span covered by the current accepted multiline mirror.
    public func ownedMultilineSourceViewport(nodeId: Int64): ?CjguiOwnedMultilineSourceViewport {
        return detachedSourceReading.ownedMultilineSourceViewport(nodeId)
    }

    /// Experimental macOS. Scroll to a byte in the accepted mirror. A stale layout or changed owner is refused.
    public func scrollOwnedMultilineToSourceByte(viewport: CjguiOwnedMultilineSourceViewport,
        sourceByte: Int64, preferInstalled!: Bool = false): ?CjguiOwnedMultilineSourceViewport {
        return detachedSourceReading.scrollOwnedMultilineToSourceByte(viewport, sourceByte,
            preferInstalled: preferInstalled)
    }

    /// Experimental macOS. Show a bounded reading slice while preserving the installed input mirror and directed selection.
    public func presentDetachedSourceViewport(viewport: CjguiOwnedMultilineSourceViewport,
        slice: CjguiRangeTextSlice, sourceByte: Int64): ?CjguiOwnedMultilineSourceViewport {
        return detachedSourceReading.presentDetachedSourceViewport(viewport, slice, sourceByte, textOwnerOperations)
    }

    /// Experimental macOS. Reveal the current installed selection start. A stale completion or unavailable backend returns false.
    public func revealInstalledOwnedMultilineSelection(completion: CjguiInstalledSelectionCompletion): Bool {
        return detachedSourceReading.revealInstalledOwnedMultilineSelection(completion)
    }

    private func traceModalReturn(stage: String, details: String): Unit {
        selectionRestoration.traceModalReturn(stage, details)
    }

    /// Experimental. Read modal-return installation state. A terminal failure ends this confirmation.
    public func modalReturnPositionState(target: CjguiComposableUiNodeReference): String {
        return modalFocus.returnPositionState(identityRegistry.acceptedNodeIdForReference(target))
    }

    /// Experimental. Hold a focused inline dismissal until its scope disappears and the ordinary mapped restore supplies a target.
    public func retainInlineDismissalUntilOwnedRestore(): Bool {
        return modalReturns.retainInlineDismissal(focusRegistration.installedSourceFacts(), layerFocus, scenes.root,
            projectedFocus.nodeId, selectionRestoration)
    }

    /// Request focus for the accepted node with this scoped identity.
    public func focusScopedNode(scope: CjguiComposableUiIdentityScope, localKey: String): Bool {
        return focusNavigation.focusScopedNode(scope, localKey, projectionRefresh)
    }

    /// Request focus for this accepted node ID. A reveal may require another accepted layout.
    public func focusAcceptedNodeById(nodeId: Int64): Bool {
        return focusNavigation.focusAcceptedNodeById(nodeId, ownerTurns, candidateCancellation, projectionRefresh)
    }

    public func focusAcceptedSemanticNode(semanticId: String): Bool {
        return focusNavigation.focusAcceptedSemanticNode(semanticId, projectionRefresh)
    }

    /// Experimental. Focus and reveal an ordinary multiline UTF-8 range. Node, resource, accepted scene and body must match.
    /// The caller validates the document version and records its selection after installation.
    public func locateAcceptedMultilineRange(nodeId: Int64, resourceId: Int64, sceneVersion: Int64,
        value: String, startByte: Int64, endByte: Int64): String {
        return focusNavigation.installAcceptedMultilineSelection(eventSchedule, selectionRestore, textSelectionTransfer,
            textBinding, layerFocus, nodeId, resourceId, sceneVersion, value,
            startByte, endByte, preserveViewport: false)
    }

    /// Experimental macOS. Restore a half-open UTF-16 range in the accepted multiline editor, preserving the reading viewport.
    /// Call on the owner turn after checking the document identity and version.
    public func restoreAcceptedMultilineSelection(nodeId: Int64, resourceId: Int64, sceneVersion: Int64,
        value: String, start16: Int64, end16: Int64): String {
        return focusNavigation.installAcceptedMultilineSelection(eventSchedule, selectionRestore, textSelectionTransfer,
            textBinding, layerFocus, nodeId, resourceId, sceneVersion, value,
            start16, end16, preserveViewport: true)
    }

    /// Experimental. Request a stable item through its accepted virtual-list index and viewport. Presentation may follow later.
    public func revealVirtualListItem(semanticId: String, itemKey: String,
        viewport: CjguiComposableUiScrollViewport): Bool {
        return focusNavigation.revealVirtualListItem(semanticId, itemKey, viewport, candidateCancellation, projectionRefresh)
    }

    /// Preserve the installed document focus across the next accepted reading layout, including font reflow.
    public func preserveFocusDuringReadingLayout(viewport: CjguiComposableUiScrollViewport): Unit {
        readingLayoutFocus.preserve(viewport, instanceToken, scenes.input,
            (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind), textBinding.session, textBinding.nativeEpoch,
            isWindowOpen, closeIntentPending, layerFocus, focusRequests, controller)
    }

    /// Freeze the accepted scroll-origin anchor for this viewport, node and source ticket.
    public func freezeScrollOriginAnchor(viewport: CjguiComposableUiScrollViewport, nodeId: Int64,
        localByte: Int64, sourceAnchor: String,
        binding: CjguiComposableUiScrollOriginBinding): ?CjguiComposableUiScrollOriginAnchor {
        return textPositions.freezeScrollOriginAnchor(nativeLifetime, scenes, presentSettlement, instanceToken,
            viewport, nodeId, localByte, sourceAnchor, binding)
    }

    /// Rebase a reading glyph through the actual bound range owner. Old
    /// geometry and new source coordinates remain separate immutable facts.
    public func rebaseScrollOriginAnchor(viewport: CjguiComposableUiScrollViewport,
        anchor: CjguiComposableUiScrollOriginAnchor, sourceByte: Int64,
        target: CjguiComposableUiScrollOriginBinding): ?CjguiComposableUiScrollOriginOwnerRebase {
        return scrollOrigin.rebaseScrollOriginAnchor(viewport, anchor, sourceByte, target)
    }

    /// Freeze the product's candidate SourceMap resolution before canonical
    /// solve; the proof cannot later be attached to a different target/map.
    public func stageRebasedScrollOrigin(viewport: CjguiComposableUiScrollViewport,
        proof: CjguiComposableUiScrollOriginOwnerRebase, targetNodeId: Int64, targetLocalByte: Int64): String {
        return scrollOrigin.stageRebasedScrollOrigin(viewport, proof, targetNodeId, targetLocalByte)
    }

    private func recordInstalledScrollOriginSource(session: CjguiTextSession, targetNodeId: Int64): Unit {
        cjguiRecordInstalledScrollOriginSource(scenes.input, scrollState, session, targetNodeId,
            textBinding.sourceEpoch)
    }

    /// 为本窗口设置滚动物理策略。None 恢复平台默认并终结当前活动。无效策略保留原配置与活动。
    public func configureScrollPhysics(policy: ?CjguiComposableUiScrollPhysicsPolicy): Bool {
        return projectionFailure.recordScrollPolicyResult(scrollState.configureScrollPhysics(policy))
    }

    /// 可发现/可校验的策略 token 入口：手写与公开生成走**同一个** token、
    /// 同一套校验与公布。未知 token 具名拒绝，原配置保持不变。
    public func configureScrollPhysicsToken(token: String): Bool {
        return projectionFailure.recordScrollPolicyResult(scrollState.configureScrollPhysicsToken(token))
    }

    /// 已声明/实际生效/支持状态/规范（单位与参数）。不把“声明过”当“已生效”。
    public func scrollPhysicsInfo(): CjguiComposableUiScrollPhysicsInfo {
        return scrollState.scrollPhysicsInfo()
    }

    /// 绑定代次更换（换绑/ABA）也必须让活动失效：同一对象留在树里不代表
    /// 它仍然是同一个滚动绑定。
    public func acceptedScrollBindingCount(): Int64 { return scrollState.acceptedScrollBindingCount() }
    public func hasActiveWindowActivities(): Bool { return scrollState.hasActiveWindowActivities() }

    /// 推进本窗口已接受的滚动活动。changed 表示请求位置已变，active 表示还需一次唤醒。
    public func stepWindowActivities(now: MonoTime): CjguiComposableUiActivityStep {
        return scrollState.stepWindowActivities(now)
    }

    /// 立即终结本窗口的全部滚动活动（close/停机/策略清除）。所有权与
    /// native 销毁仍按既有规则释放，不在这里发明新的生命周期。
    public func stopWindowActivities(): Unit { scrollState.stopWindowActivities() }

    /// 显式定位/显式 reveal 的接管入口：活动在**接受后**由新请求接管，
    /// 旧推进票据立即失效；这里只终结活动，不替调用方写位置。
    public func takeOverScrollActivity(viewport: CjguiComposableUiScrollViewport): Unit {
        scrollState.takeOverScrollActivity(viewport)
    }

    private func reconcileScrollActivitiesAfterAcceptance(): Unit {
        scrollState.reconcileScrollActivitiesAfterAcceptance(scenes.input, instanceToken,
            acceptedSemanticBindings, projectionFailure)
    }

    // Text input and recovery

    public func cancelComposition(): String { return presentationSurface.cancelComposition() }

    /// Reanchor the live marked run onto the new proxy base at the specified UTF-16 replacement range.
    /// Native checks the accepted binding and marked text. The return value reports the platform outcome.
    public func reanchorActiveComposition(newBaseText: String, replacementStart16: Int64,
        replacementLength16: Int64): CjguiCompositionReanchorReceipt {
        return presentationSurface.reanchor(newBaseText, replacementStart16, replacementLength16)
    }

    /// Read whether the renderer accepted the window’s request for explicit edit deltas.
    public func isTextRangeEditDeltaDeliveryEnabled(): Bool { return textRangeEditDeltaDeliveryEnabled }
    /// 当前范围会话实际绑定的节点号。无绑定时返回 −1。
    public func ownedTextSessionBoundNodeId(): Int64 { return textBinding.surface.nodeId }
    /// Roll back the speculative proxy to the committed node value and adopt
    /// the exact selection native confirms for that scene.

    /// Number of successful proxy rollbacks after refused range edits.
    public func refusedRangeTextRecoveryCount(): Int64 { return proxyRecovery.recoveryCount() }
    /// Number of refused-edit proxy recoveries that failed.
    public func refusedRangeTextFailureCount(): Int64 { return proxyRecovery.failureCount() }
    /// True while a refused range edit still needs its proxy rolled back.
    public func isRefusedRangeTextRecoveryPending(): Bool { return proxyRecovery.isPending() }

    /// Bind the owner’s bounded text mirror to this node and resource. Rebinding invalidates the prior session and its receipts.
    /// With composition arbitration enabled, the sink must implement CjguiRangeTextCompositionSink. A missing claim refuses begin.
    public func bindRangeTextSession(nodeId: Int64, semanticId: String, source: CjguiRangeTextSource,
        sink: CjguiRangeTextEditSink, resourceId: Int64, nodeKind: Int64,
        materializeLimit!: Int64 = 65536, compositionArbitration!: Bool = false,
        materializeUtf16Limit!: Int64 = 0): CjguiTextSession {
        return textSessionLifecycle.bindRangeTextSession(nodeId, semanticId, source, sink, resourceId, nodeKind,
            materializeLimit: materializeLimit, compositionArbitration: compositionArbitration, materializeUtf16Limit: materializeUtf16Limit)
    }

    /// Adopt the focused accepted TEXT node for the bound source after native confirms its exact value and installed selection.
    public func usePresentationTextSessionSurface(nodeId: Int64, resourceId: Int64,
        sceneVersion: Int64, value: String, start16: Int64, end16: Int64): Bool {
        return presentationSurface.adopt(nodeId, resourceId, sceneVersion, value, start16, end16)
    }

    public func releasePresentationTextSessionSurface(): Unit { presentationSurface.release() }
    /// 交回会话所有权：解绑并清空身份，之后该节点的范围意图重新由 owner 判决。
    public func releaseTextSession(): Unit { textSessionLifecycle.releaseTextSession() }
    /// 实验重锚模式。默认 0 关闭，−1 在安装后重装 marked 状态，−2 保持未标记。
    public func setCompositionReanchorExperiment(mode: Int64): Unit { composition.setReanchorMode(mode) }
    public func textSession(): Option<CjguiTextSession> { return textBinding.session }

    /// 绑定节点的镜像正文。消费方在 `buildUi` 里原样发布它，投影与判决才同源：
    /// native 代理不会再拿到会话没见过的长度。未绑定会话时为空串。
    public func textSessionMirrorText(): String {
        return match (textBinding.session) {
            case Some(session) => session.mirrorText()
            case None => ""
        }
    }

    /// 范围意图判决总数，等于接受写入、拒绝和零写入选区判决之和。
    public func textSessionRangeDecisionCount(): Int64 { return textSessionCounters.rangeDecisionCount() }

    /// 成功的零写入选区意图（移动/扩选）数。
    public func textSessionZeroWriteSelectionCount(): Int64 {
        return textSessionCounters.zeroWriteSelectionCount()
    }

    /// 会话释放前的终局计数快照（带绑定身份）；从未绑定过为 None。窗口关闭后
    /// 活计数为 0，汇总读这份终局。
    public func textSessionTerminalCounters(): ?CjguiTextSessionTerminalCounters {
        return textSessionCounters.terminalCounters()
    }

    /// 范围意图中由正文所有者接受的实际写入次数。组字判决另行计数。
    public func textSessionAcceptedCount(): Int64 { return textSessionCounters.acceptedCount() }
    /// 范围意图中被具名拒绝的次数：owner 冲突、校准锁、越界或组字占位。组字相位的
    /// 拒绝不计入这里，见 `textSessionCompositionRefusalCount`。
    public func textSessionRefusedCount(): Int64 { return textSessionCounters.refusedCount() }

    /// 最近一次判决的完整身份（seq/ticket/accepted/reason/镜像修订/上下文代次），
    /// 供消费方在界面上报告"这笔输入为什么没进正文"。
    public func textSessionLastDecision(): Option<CjguiTextSessionEdit> {
        return textSessionCounters.lastDecisionValue()
    }

    /// 窗口把恢复回执交回会话并成功解锁的次数。
    public func textSessionRestoreCount(): Int64 { return textSessionCounters.restoreCount() }
    /// 代理已回滚但会话仍锁着的次数：回执身份不符、镜像未准备或重试耗尽。
    /// 非零必须报告，不能当作已恢复。
    public func textSessionRestoreFailureCount(): Int64 { return textSessionCounters.restoreFailureCount() }
    /// 窗口判决过的组字相位数（update/commit/cancel 各计一次）。
    public func textSessionCompositionDecisionCount(): Int64 { return composition.decisions() }
    /// 组字相位里被会话具名拒绝的次数（基版本失效/换段/内部选区越界/组合未激活）。
    public func textSessionCompositionRefusalCount(): Int64 { return composition.refusals() }
    /// 代次或身份不符而被窗口消费掉的旧组字事件数。它们从不进入会话或 owner：
    /// 非零是换绑/销毁清理真实发生过的证据，不是待处理队列。
    public func textSessionCompositionStaleRefusalCount(): Int64 { return composition.staleRefusals() }
    public func textSessionStaleSelectionEventCount(): Int64 { return selectionInput.staleCount() }
    /// 最近一次组字相位的具名原因（`accepted` 或拒绝原因）。
    public func textSessionLastCompositionReason(): String { return composition.reason() }
    /// 最近一次组字判决失败的底层原因（当前仅 `composition_reanchor_unavailable`
    /// 路径填充 `native_context_lost`）；与 reason 一起构成消费方可判别的失败分类。
    public func textSessionLastCompositionCause(): String { return composition.cause() }

    /// Read the bound session’s recovery draft after interrupted composition. Consume or discard it by its original draft ID.
    public func textSessionRecoveryDraft(): ?CjguiTextSessionRecoveryDraft {
        return textBinding.textSessionRecoveryDraft()
    }

    /// 全部未处理恢复草稿(新→旧)与防御性挤出计数:多份并存时消费方按身份显示、
    /// 按身份取回/放弃,不把 A 的通知错配到 B 的动作上。
    public func textSessionRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        return textBinding.textSessionRecoveryDrafts()
    }

    public func textSessionRecoveryDraftsDisplaced(): Int64 {
        return textBinding.textSessionRecoveryDraftsDisplaced()
    }

    /// Opt in only for the exact installed receiver while its owner is temporarily unavailable.
    public func beginDeferredTextInput(): ?CjguiDeferredTextInputDraft {
        return caretInput.beginDeferredTextInput()
    }

    /// Detaching freezes the draft. It then belongs to the consumer until explicitly cleared.
    public func deferredTextInput(identity: UInt64, detach!: Bool = false): ?CjguiDeferredTextInputDraft {
        return caretInput.deferredTextInput(identity, detach: detach)
    }

    /// Submit once through the original receiver’s edit path. A recovered handoff requires its actual successor transfer.
    public func submitDeferredTextInput(identity: UInt64, successorTransfer!: UInt64 = 0u64): Bool {
        return caretInput.submitDeferredTextInput(identity, successorTransfer, ownerHandoff, initialTextFocus)
    }

    public func clearDetachedTextInput(identity: UInt64): Bool {
        return caretInput.clearDetachedTextInput(identity)
    }

    /// Freeze the original input prefix and retain its complete refused drafts
    /// before a consumer changes document ownership. No old coordinate is replayed.
    public func prepareTextSessionUnbind(): Bool { return textSessionLifecycle.prepareTextSessionUnbind() }

    /// A consumer has copied this complete input draft into a holder under its
    /// original document identity. Release native's reservation without writing.
    public func acknowledgeTextSessionRecoveryDraftOwnership(draftId: Int64): Bool {
        return caretInput.acknowledgeRecovery(textBinding.session, draftId)
    }

    /// Retired inputs retain their original binding identity. They are not
    /// candidates for automatic insertion into the current document.
    public func retiredTextSessionRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        return caretInput.retiredRecoveryDrafts()
    }

    private func finishMacCaretInput(outcome: UInt32): Bool { return caretInput.finish(outcome, ownerHandoff) }

    /// Retain this exact current source proof in the existing visual-input FIFO.
    /// The historical installed source never becomes an accepted paint ticket.
    public func retainInstalledTextIntent(proof: CjguiInstalledTextIntentProof,
        preferredX!: Float64 = -1.0): Bool {
        if (!isWindowOpen || !caretInput.residentTextIntentIsCurrent(proof)) { return false }
        return caretInput.retainInstalledIntent(proof, preferredX)
    }

    /// Run the original retained delete. A new owner edit receipt permits release. Native installation confirms its successor.
    public func performRetainedTextMutation(sequence: UInt64, mutation: () -> Unit): Bool {
        return caretInput.performRetainedMutation(sequence, mutation, ownerHandoff, candidateObserver,
            textSessionCounters, projectionRefresh)
    }

    /// Retain an actual native arrow for a deferred cross-node move. Each item must match its predecessor in the bounded FIFO.
    public func retainVisualInputIntent(inputSequence: UInt64, previousInputSequence: UInt64,
        rendererSessionGeneration: UInt64, sourceTicket: CjguiAcceptedSelectionTicket,
        direction: String, shift: Bool, preferredX: Float64, transferId: UInt64): Bool {
        return caretInput.retainVisualIntent(inputSequence, previousInputSequence, rendererSessionGeneration,
            sourceTicket, direction, shift, preferredX, transferId)
    }

    /// Read the oldest retained intent. The caller must revalidate its source
    /// ticket and owner descriptor before performing the requested movement.
    public func pendingVisualInputIntent(): ?CjguiVisualInputIntent { return caretInput.pendingVisualIntent() }
    /// Revalidate the retained input before moving. A stale source retires the remaining FIFO suffix.
    public func visualInputIntentHeadIsCurrent(): Bool { return caretInput.visualHeadIsCurrent(ownerHandoff) }

    /// Experimental: false settlement can mean this same installed B only owes
    /// its native confirmation. It must not be submitted or aborted again.
    public func visualInputIntentConfirmationPending(sequence: UInt64): Bool {
        return caretInput.visualConfirmationPending(sequence)
    }

    /// Bind the transfer cell created for this retained FIFO head.
    public func bindVisualInputTransfer(sequence: UInt64, transferId: UInt64): Bool {
        return caretInput.bindVisualTransfer(sequence, transferId)
    }

    /// Settle the FIFO head. Commit may rebase the immediate successor, a boundary preserves its ticket, and abort closes the suffix.
    public func settleVisualInputIntent(sequence: UInt64, outcome: CjguiVisualInputIntentOutcome,
        acceptedSource!: ?CjguiAcceptedSelectionTicket = None,
        acceptedPreferredX!: Float64 = -1.0): Bool {
        return caretInput.settleVisual(sequence, outcome, acceptedSource, acceptedPreferredX, ownerHandoff)
    }

    public func handlePlainVerticalIntent(down: Bool, shift: Bool): CjguiPlainIntentDisposition {
        return plainNavigation.handlePositionIntent(false, down, shift, this)
    }

    /// Astra 冻结身份（2026-09-30）：接管时冻结 (会话对象, 绑定代次)；此后任一
    /// 时点窗口当前拥有的会话不再是同一对象、或绑定代次已推进（同 node/同文字
    /// 换文档/重绑/呈现面切换都推进代次）⇒ 旧意图身份失效，具名拒绝。
    private func frozenBindingStillOwned(frozen: CjguiTextSession, epochFrozen!: UInt64): Bool {
        // 绑定代次（每次重绑/释放/呈现面切换推进）+ 窗口当前拥有的会话仍绑定在
        // 冻结时的节点上——对象替换必然推进代次，代次相等即同一绑定代。
        if (textBinding.nativeEpoch != epochFrozen) {
            return false
        }
        match (textBinding.session) {
            case Some(current) =>
                return current.isBound() && current.boundNode() == frozen.boundNode()
            case None => return false
        }
    }

    /// 重置垂直意图的首选列位（水平意图/点击/编辑后由产品或窗口调用）。
    public func resetPlainVerticalPreferredX(): Unit { textPositions.resetPreferredX() }
    /// Astra：点击/外部选区安装/换绑等使旧位置分支明确失效——下次普通意图从
    /// 当前选择经停靠点解析器重解析（产品在 INPUT 点击与模式切换处调用）。
    public func invalidatePlainPositionBranch(): Unit { textPositions.invalidatePlainAffinity() }

    private func traceOwnerBoundaryDecision(stage: String, changeCalled: Bool): Unit {
        ownerHandoff.traceBoundary(stage, changeCalled)
    }

    private func retireOwnerSelectionHandoff(reason: String): Unit { ownerHandoff.retire(reason) }

    /// Ask whether the live handoff permits a new owner write before starting that operation.
    public func admitTextOwnerWrite(previous: ?CjguiSharedOperationOwnerWriteAdmission):
        CjguiSharedOperationOwnerWriteAdmission {
        return ownerHandoff.admitOwnerWrite(previous, initialTextFocus)
    }

    /// Run one selection-only owner operation against its bound source and seal the resulting choice.
    public func performTextOwnerSelectionMove(change: () -> Bool): Bool {
        return textOwnerOperations.performSourceSelectionMove(change)
    }

    /// The recovery draft is optional and must still belong to this operation's
    /// original selection. The owner separately verifies the recovery before submitting.
    public func performTextOwnerSelectionChange(change: () -> (Bool, Int64, Int64),
        openingRecoveryDraft!: UInt64 = 0u64): Bool {
        if (!internalRendererOwnerHandoffSupported() || textBinding.session.isNone()) {
            this.traceOwnerBoundaryDecision("unbound_direct", true)
            return change()[0]
        }
        if (textSelectionTransfer.installInProgress()) { this.traceOwnerBoundaryDecision("selection_commit_active", false); return false }
        if (this.closeStopsNewOwnerWork()) { this.traceOwnerBoundaryDecision("window_closing", false); return false }
        if (caretInput.isDispatching() && caretInput.prefix().isSome() && internalRendererOwnerHandoffSupported() &&
            caretInput.prefix().getOrThrow().eventKind == 34u32) {
            return this.performCaretOwnerSelectionChange(change)
        }
        if (!textOwnerOperations.prepareOwnerSelectionChange()) { return false }
        let session = textBinding.session.getOrThrow()
        let before = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value;
            case None => this.traceOwnerBoundaryDecision("source_selection_unavailable", false); return false
        }
        let identity = match (ownerHandoff.beginSelectionChange(before)) {
            case CjguiOwnerChangeAdmission.Refused => return false
            case CjguiOwnerChangeAdmission.Uninstalled => return change()[0]
            case CjguiOwnerChangeAdmission.Prepared(value) => value
        }
        var returned = false
        try {
            this.traceOwnerBoundaryDecision("handoff_change", true)
            let outcome = change()
            returned = true
            return textOwnerOperations.acceptOwnerSelectionChange(session, before, identity, openingRecoveryDraft, outcome)
        } finally {
            if (!returned) { this.retireOwnerSelectionHandoff("owner_operation_failed") }
        }
    }

    private func performCaretOwnerSelectionChange(change: () -> (Bool, Int64, Int64)): Bool {
        let input = caretInput.prefix().getOrThrow()
        let before = match (caretInput.sourceTicket()) { case Some(value) => value; case None => return false }
        let session = textBinding.session.getOrThrow()
        let receiptPolicy = caretInput.requiresOwnerCommandReceipt() && internalRendererOwnerCommandReceiptSupported()
        if (!input.isValidFor(34u32) || !session.selectionTicketMatches(before)) { return false }
        let source = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        let handoff = match (textOwnerOperations.prepareCaretOwnerSelectionChange(input, session, source, receiptPolicy,
            candidateCancellation, nativeOutcome)) {
            case Some(value) => value
            case None => return false
        }
        let handoffIdentity = handoff.identity
        caretInput.associateHandoff(handoffIdentity)
        var returned = false
        try {
            let outcome = change()
            returned = true
            return textOwnerOperations.acceptCaretOwnerSelectionChange(session, before, input, source, handoff,
                handoffIdentity, receiptPolicy, outcome, nativeOutcome, controller)
        } finally {
            if (!returned) {
                this.retireOwnerSelectionHandoff("owner_command_callback_exception")
                let _ = this.finishMacCaretInput(3u32)
                this.requestRefresh()
            }
        }
    }

    /// Experimental: currently the macOS keyboard FIFO; other platforms keep their strict default.
    public func supportsDocumentHistoryOwnerReceiptCommands(): Bool {
        return internalRendererOwnerCommandReceiptSupported()
    }

    /// 用已接受的视觉落点移动或扩展当前会话选区。普通移动先折叠已有选区。
    /// 镜像边缘和文档边缘有各自的结果。准备不足或拒绝时保持选区。
    public func handlePlainHorizontalIntent(left: Bool, shift: Bool): CjguiPlainIntentDisposition {
        return plainNavigation.horizontal(left, shift, this)
    }

    // Selection and geometry

    /// Experimental. Return the closest visible intersection among the supplied accepted text nodes.
    public func nearestVisibleTextNodeAtAcceptedPoint(candidates: Array<Int64>,
        x: Float64, y: Float64): ?Int64 {
        return pointerInput.nearestTextNode(scenes.input, candidates, x, y)
    }

    /// Renderer status for a read-only text hit in the accepted layout. A missing accepted node can be retried.
    public func hitTestComposableTextStatus(nodeId: Int64, x: Float64, y: Float64): Int64 {
        return geometryQueries.hitTestComposableTextStatus(nodeId, x, y)
    }

    public func hitTestComposableText(nodeId: Int64, x: Float64, y: Float64): ?(Int64, Int64) {
        return cjguiHitTestComposableText(sessionToken, scenes.input.version, nodeId, x, y)
    }

    /// Return status, UTF-8 display byte and affinity from one hit. Ticket 0 selects the current scene.
    /// Captured points can be clamped to this node and clip.
    public func hitTestComposableTextDetailed(nodeId: Int64, x: Float64, y: Float64,
        sceneTicket!: UInt64 = 0, clampToVisible!: Bool = false): (Int32, Int64, Int64) {
        return geometryQueries.hitTestComposableTextDetailed(nodeId, x, y, sceneTicket: sceneTicket,
            clampToVisible: clampToVisible)
    }

    /// True during dispatch when this text point can be mapped from an older
    /// physically presented frame to the current binding.
    public func hasEarlierPresentedTextHit(nodeId: Int64, x: Float64, y: Float64): Bool {
        if (let Some(presentation) <- pointerInput.presentedTextAt(x, y, scenes.input.version)) {
            return pointerInput.mapPresentedTextPoint(pointerContext(), presentation, nodeId, true).isSome()
        }
        return false
    }

    /// Measure text with the same session-backed metrics used by window layout.
    public func measureComposableText(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        return this.textMeasurer.measure(value, style, maximumWidth)
    }

    /// The font-environment key behind the numbers above, so a caller can bind a
    /// cached measurement set to the environment that produced it.
    public func textMeasurementEnvironmentKey(): String {
        return this.textMeasurer.layoutMeasurementEnvironmentKey()
    }

    @When[os == "Windows"]
    private func restageAcceptedPreviewSelectionDecoration(): Unit {
        let publication = match (selectionPaintState.current()) { case Some(value) => value; case None => return }
        match (publication) {
            case CjguiPreviewSelectionPaintPublication.Restore(basis, clearPending) =>
                this.restageOrdinaryRestoreSelectionPaint(basis, clearPending)
            case _ => selectionPaintState.restageTransferredPreviewPaint(nativeLifetime, scenes, textBinding,
                controller, displayEffects, publication)
        }
    }

    @When[os != "Windows"]
    private func restageAcceptedPreviewSelectionDecoration(): Unit {}

    // A temporary mapping/prepare refusal retains this logical publication.
    // Only an identity change retires it; a normal scene is not an ACK.
    private func restageOrdinaryRestoreSelectionPaint(basis: CjguiAcceptedSelectionPaintBasis,
        clearPending: Bool): Unit {
        selectionPaintState.restageOrdinaryRestore(nativeLifetime, scenes, textBinding, textSelectionTransfer,
            controller, displayEffects, nativeOutcome, basis, clearPending)
    }

    public func textGeometryPendingReason(): String {
        return "pending"
    }

    public func textGeometryIdentity(nodeId: Int64): CjguiComposableTextGeometryIdentity {
        return CjguiComposableTextGeometryIdentity(nodeId, this.contentVersionForGeometry(),
            this.layoutVersionForGeometry(), this.transformVersionForGeometry())
    }

    public func contentVersionForGeometry(): Int64 { return this.geometryContentVersion }
    public func layoutVersionForGeometry(): Int64 { return this.geometryLayoutVersion }
    public func transformVersionForGeometry(): Int64 { return this.geometryTransformVersion }

    /// Declare selection, caret and IME insertion geometry against one accepted identity.
    public func declareTextInteraction(nodeId: Int64, anchorDisplayByte: Int64, focusDisplayByte: Int64,
        contentVersion: Int64, layoutVersion: Int64, caretWidthPt: Float64,
        affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiComposableTextGeometry {
        return this.declareTextInteractionTicketed(nodeId, anchorDisplayByte, focusDisplayByte,
            contentVersion, layoutVersion, caretWidthPt, UInt64(scenes.input.version), affinity)
    }

    // Resolve display bytes in one accepted scene. Affinity distinguishes the two visual stops at a soft wrap.
    private func declareTextInteractionTicketed(nodeId: Int64, anchorDisplayByte: Int64, focusDisplayByte: Int64,
        contentVersion: Int64, layoutVersion: Int64, caretWidthPt: Float64,
        sceneTicket: UInt64, affinity: UInt32): CjguiComposableTextGeometry {
        let request = CjguiTextInteractionRequest(nodeId, anchorDisplayByte, focusDisplayByte, contentVersion,
            layoutVersion, sceneTicket, scenes.input.version, geometryContentVersion,
            geometryLayoutVersion, geometryTransformVersion)
        return geometryQueries.textInteraction(request, affinity, caretWidthPt)
    }

    /// Experimental. Observe the published caret. A new owner, selection or binding stays pending until its own completion.
    public func acceptedInputCaret(nodeId: Int64, displayByte: Int64, contentVersion: Int64,
        layoutVersion: Int64, affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiComposableTextGeometry {
        let identity = CjguiComposableTextGeometryIdentity(nodeId, contentVersion, layoutVersion,
            geometryTransformVersion)
        if (!isWindowOpen || contentVersion != geometryContentVersion || layoutVersion != geometryLayoutVersion) {
            return CjguiComposableTextGeometry.pending(identity, "stale_layout")
        }
        return geometryQueries.acceptedCaret(identity, displayByte, affinity)
    }

    public func textCaretRect(nodeId: Int64, displayByteOffset: Int64, contentVersion: Int64, layoutVersion: Int64): CjguiComposableTextGeometry {
        return this.declareTextInteraction(nodeId, displayByteOffset, displayByteOffset, contentVersion, layoutVersion,
            1.0)
    }

    /// Declare the accepted layout’s 1.5-point insertion bar for this turn. A negative node ID withdraws it.
    public func declareInputCaretBar(nodeId: Int64, x: Float64, y: Float64, w: Float64, h: Float64): Int32 {
        return unsafe { cjgui_internal_renderer_declare_input_caret(this.sessionToken, nodeId, x, y, w, h) }
    }

    public func declareInputCaretBarAbsent(): Int32 {
        return unsafe { cjgui_internal_renderer_declare_input_caret(this.sessionToken, -1, 0.0, 0.0, 0.0, 0.0) }
    }

    /// B2:同一 session 下的状态查询(供 rangeRects 映射具名原因)。
    private func cjguiTextGeometryCaretStatus(nodeId: Int64, displayByte: Int64): Int32 {
        return cjguiTextGeometryCaretStatus(this.sessionToken, nodeId, displayByte, 1.0,
            UInt64(scenes.input.version))
    }

    public func textRangeRects(nodeId: Int64, startDisplayByte: Int64, endDisplayByte: Int64, maxRects: Int64): Array<CjguiComposableTextGeometry> {
        return cjguiTextRangeRects(CjguiTextRangeRectsFacts(sessionToken, scenes.input.version,
            geometryContentVersion, geometryLayoutVersion, geometryTransformVersion),
            nodeId, startDisplayByte, endDisplayByte, maxRects)
    }

    /// Whether the platform can display an accepted selection using native proxy paint or framework-staged decoration.
    public func supportsProxySelectionPaint(): Bool {
        return internalRendererSupportsProxySelectionPaint() ||
            internalRendererSupportsStagedPreviewSelectionPaint()
    }

    /// Whether the renderer can stage bounded selection decoration over accepted text layout, including cross-node ranges.
    public func supportsStagedPreviewSelectionPaint(): Bool {
        return internalRendererSupportsStagedPreviewSelectionPaint()
    }

    /// 在同一已接受排版和文字票据上按视觉行移动，保留首选横坐标。Ready 返回本地 UTF-8 落点。
    /// 行边界、排版未就绪和票据失效各有具名结果，保持当前插入点。
    public func verticalMoveOnAcceptedLayout(nodeId: Int64, caretDisplayByte: Int64, down: Bool,
        preferredX!: Float64 = -1.0, expectedText!: String = "",
        caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVerticalMoveResult {
        return textPositions.verticalMoveOnAcceptedLayout(nativeLifetime, scenes, textBinding, nodeId, caretDisplayByte, down,
            preferredX: preferredX, expectedText: expectedText, caretAffinity: caretAffinity)
    }

    /// Hit an accepted text node’s first or last visual row at the retained X. Recheck the concrete stop in the same layout and scene.
    public func landingOnAcceptedNodeEdge(nodeId: Int64, lastVisualLine: Bool,
        preferredX: Float64, expectedText: String): CjguiNodeEdgeLandingResult {
        return textPositions.landingOnAcceptedNodeEdge(nativeLifetime, scenes, textBinding, nodeId,
            lastVisualLine, preferredX, expectedText)
    }

    /// Freeze the installed source and bind the accepted target’s local TextKit intersection. Return its native transfer identity.
    public func prepareSelectionTransferFromInstalledSource(ticket: CjguiAcceptedSelectionTicket, targetAnchor16: Int64,
        targetFocus16: Int64): ?UInt64 {
        return selectionRestoration.prepareTransfer(ticket, targetAnchor16, targetFocus16)
    }

    /// Read the platform gesture result only while its original selection and window identity are current.
    public func readSelectionGestureCompletion(): (String, ?CjguiSelectionGeometryRequest, Array<UInt64>) {
        return selectionGeometry.readSelectionGestureCompletion(textBinding, nativeLifetime, instanceToken)
    }

    /// Experimental read-only expectation; no setter, owner lock or UI call.
    public func freezeSelectionGeometryRequest(): ?CjguiSelectionGeometryRequest {
        return selectionGeometry.freezeSelectionGeometryRequest(textBinding, nativeLifetime, instanceToken)
    }

    private func promoteAcceptedSelectionGeometry(observation: ?CjguiSelectionGeometryRequest): Unit {
        // This function runs only after successful acceptance. Absence or loss
        // of source eligibility retires the old observation; cancellation never
        // calls it. Do not fill a missing candidate from the live session.
        let previous = selectionGeometry.beginPromotion()
        let request = match (observation) { case Some(value) => value; case None => return }
        let node = match (geometryQueries.eligibleSelectionNode(request)) {
            case Some(value) => value
            case None => return
        }
        // Only the candidate's immutable request is promoted. A newer live
        // choice makes this observation pending/refused for that new caller.
        let basis = CjguiAcceptedSelectionGeometry(request, scenes.input.version,
            projectionRevisions.acceptedResizeVersion, geometryTransformVersion, acceptedSemanticBindings.currentEpoch(node))
        let (changed, revealLease) = match (geometryQueries.revealAcceptedChoice(previous, basis,
            projectionRevisions, selectionGeometry, projectionRefresh)) {
            case Some(update) => update
            case None => return
        }
        if (changed) { geometryTransformVersion += 1 }
        selectionGeometry.publishAccepted(CjguiAcceptedSelectionGeometry(request,
            scenes.input.version, projectionRevisions.acceptedResizeVersion, geometryTransformVersion,
            acceptedSemanticBindings.currentEpoch(node), nativeLayoutLease: revealLease))
    }

    @When[os == "Windows"]
    private func semanticSelectionGeometryVersion(candidate: Int64): Int64 { return scenes.input.version }

    @When[os != "Windows"]
    private func semanticSelectionGeometryVersion(candidate: Int64): Int64 { return candidate }

    /// Read accepted selection geometry under the expected identity and recheck the owner, scene and transform after the native query.
    public func readAcceptedSelectionGeometry(expected: CjguiSelectionGeometryRequest,
        localByte: Int64): CjguiSelectionGeometryObservation {
        return geometryReader.readAcceptedSelectionGeometry(expected, localByte, this)
    }

    public func acceptedTextPosition(nodeId: Int64, byte: Int64,
        affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiAcceptedTextPosition {
        return geometryQueries.acceptedTextPosition(nodeId, byte, affinity: affinity)
    }

    public func positionWorkCounts(): Array<UInt64> { return cjguiAcceptedPositionWorkCounts(sessionToken) }

    public func freezeAcceptedSelection(nodeId: Int64): ?CjguiAcceptedSelectionTicket {
        return textSelectionTransfer.freezeAcceptedSelection(textBinding, scenes, nodeId)
    }

    /// Read the transfer identity for this installed node and resource. Input still requires the matching source choice and native range.
    public func acceptedSelectionTransferId(nodeId: Int64, resourceId: Int64): UInt64 {
        return selectionReceipts.acceptedTransferId(nodeId, resourceId)
    }

    /// Commit a mapped selection. Native rejection preserves the entire prior selection. The publication callback must be total.
    public func commitAcceptedSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64): Bool {
        return selectionInstallation.commitAcceptedSelectionAttempt(ticket, sourceAnchor16, sourceFocus16,
            proxyStart16, proxyEnd16, publish, selectionTransferId: selectionTransferId).committed
    }

    /// Experimental. Admit an ordinary mapped selection under the original ticket. Only the installed terminal invokes publication.
    public func submitAcceptedSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, proxyOnlyPaint!: Bool = false): CjguiSelectionSubmission {
        return selectionSubmission.submit(ticket, sourceAnchor16, sourceFocus16, proxyStart16, proxyEnd16,
            publish, proxyOnlyPaint: proxyOnlyPaint)
    }

    /// Global UTF-8 counterpart: retaining the focus proxy does not materialize
    /// or shorten the directed source range (including a whole-document choice).
    public func submitAcceptedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, proxyOnlyPaint!: Bool = false, retainedInputSequence!: UInt64 = 0u64): CjguiSelectionSubmission {
        if (!contextMenu.isSelecting()) {
            let publication = contextMenu.parkedTextHitPublication(ticket,
                { => selectionReceipts.currentInstallation() }, publish)
            return selectionSubmission.submitSource(ticket, sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16,
                publication, proxyOnlyPaint: proxyOnlyPaint, retainedInputSequence: retainedInputSequence)
        }
        let publication = contextMenu.selectionPublication(ticket, sourceAnchorByte, sourceFocusByte,
            { => selectionReceipts.currentInstallation() }, publish, modalReturns)
        return selectionSubmission.submitSource(ticket, sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16,
            publication, proxyOnlyPaint: proxyOnlyPaint, retainedInputSequence: retainedInputSequence,
            admitRestore: { id => contextMenu.bindSelectionRestore(id, modalReturns) })
    }

    /// Experimental. Commit global UTF-8 endpoints under the same owner decision as the local UTF-16 intersection.
    public func commitAcceptedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64): Bool {
        return selectionInstallation.commitAcceptedSourceSelectionAttempt(ticket, sourceAnchorByte, sourceFocusByte,
            proxyStart16, proxyEnd16, publish, selectionTransferId: selectionTransferId).committed
    }

    private func retireCommittedSelectionTransfer(context: CjguiSelectionTransferProofContext): Bool {
        return textSelectionTransfer.retireCommitted(context, sessionToken, { reason => lastNativeFailure = reason })
    }

    public func requestTextSelectionRestore(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64): Int64 {
        return this.requestTextSelectionRestoreInternal(nodeId, resourceId, nodeKind, value, start16, end16,
            preserveInitialIntent: false)
    }

    private func requestTextSelectionRestoreInternal(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64, preserveInitialIntent!: Bool,
        traceOrigin!: String = "text_public"): Int64 {
        return selectionRestoration.requestProxy(nodeId, resourceId, nodeKind, value, start16, end16,
            preserveInitialIntent: preserveInitialIntent, traceOrigin: traceOrigin)
    }

    /// Experimental. Queue one mapped original ticket. Geometry may be prepared again. foregroundOnly waits for eligible opening focus.
    public func requestAcceptedSelectionRestore(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, sourceCoordinatesAreBytes!: Bool = false, proxyOnlyPaint!: Bool = false,
        foregroundOnly!: Bool = false, retainedInputSequence!: UInt64 = 0u64,
        completesInlineDismissal!: Bool = false): Int64 {
        return selectionRestoration.requestMapped(ticket, sourceAnchor16, sourceFocus16, proxyStart16, proxyEnd16,
            publish, sourceCoordinatesAreBytes: sourceCoordinatesAreBytes, proxyOnlyPaint: proxyOnlyPaint,
            foregroundOnly: foregroundOnly, retainedInputSequence: retainedInputSequence,
            completesInlineDismissal: completesInlineDismissal)
    }

    public func requestOwnedSelectionRestore(): Bool {
        return selectionRestoration.enqueueOwned(false) >= 0
    }

    /// Experimental. Capture opening focus before the first scene. Installation waits for the accepted node and an active, visible window.
    public func requestInitialOwnedTextFocusRestore(): Bool {
        return initialTextFocus.requestInitialOwnedTextFocusRestore(textBinding)
    }

    /// Read the held restore request ID, or −1 when empty. Use it with selectionRestoreState to observe actual installation.
    public func pendingSelectionRestoreId(): Int64 { return selectionRestoration.pendingId() }

    /// Retire one pending restore after a consumer observes a newer author
    /// focus choice. The request id prevents cancelling another focus move.
    public func cancelSelectionRestoreForAuthorFocus(requestId: Int64): Bool {
        return selectionRestoration.cancelForAuthorFocus(requestId)
    }

    /// Experimental. Read the last installed selection while its owner version, binding and session remain current.
    /// The synchronous notification precedes the next captured input.
    public func installedSelectionCompletion(): ?CjguiInstalledSelectionCompletion {
        return selectionReceipts.currentInstallation()
    }

    public func selectionRestoreState(requestId: Int64): String {
        return selectionRestoration.stateForRequest(requestId)
    }

    /// Deliver complete records to the actual consumer, then acknowledge removal.
    /// The historical method name remains compatible; logging alone never ACKs.
    public func drainSourceInstallRecoveryLog(): Int64 {
        return cjguiDrainSourceInstallRecoveryLog(nativeLifetime, controller)
    }

    /// The host drives this after draining events and at accepted boundaries.
    /// Focus is part of installation, never inferred from the cached triple.
    public func pumpPendingSelectionRestore(): Unit { selectionSubmission.pump() }

    /// 按平台的视觉顺序查询相邻字素，镜像与呈现文本共用场景和文字票据。AtBoundary 表示已确认的视觉边界。
    public func visualHorizontalNeighborOnAcceptedLayout(nodeId: Int64, caretDisplayByte: Int64,
        left: Bool, expectedText!: String = "", caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVisualNeighborResult {
        return textPositions.visualHorizontalNeighborOnAcceptedLayout(nativeLifetime, scenes, textBinding, nodeId, caretDisplayByte, left,
            expectedText: expectedText, caretAffinity: caretAffinity)
    }

    /// 读回当前焦点是否已安装到 owned 输入节点，供模式切换后重装选区。
    public func ownedInputFocusInstalled(): Bool { return selectionRestoration.ownedInputFocusInstalled() }

    /// 按当前绑定立即重装代理选区，即便恢复标志已清除。返回 native 确认的选区是否匹配。
    public func reinstallOwnedSelectionToProxyNow(): Bool {
        return selectionSubmission.reinstallOwnedSelectionToProxyNow()
    }

    /// 在焦点重建后恢复仍待安装的 owned 选区，返回会话是否已完成恢复。
    public func restoreOwnedTextSelectionNow(): Bool {
        return selectionSubmission.restoreOwnedTextSelectionNow(refreshState)
    }

    // Package fixtures

    /// Test-only: enable/disable the bounded per-write trace above.
    public func testSetSceneWriteTrace(enabled: Bool): Unit {
        diagnostics.setSceneWriteTrace(enabled)
        scrollState.resetWheelTrace()
    }

    /// Test-only: why this window first stopped being open ("" while it is open),
    /// with the native event kind/status that triggered it when there was one.
    public func testCloseTrace(): String { return closeRequests.testCloseTrace() }

    /// Test observation of the latest successful native submission, its monotonic time, version and count.
    public func testLastNativeSubmissionSnapshot(): ?CjguiComposableUiNativeSubmissionSnapshot {
        return displayEffects.lastFullSubmission
    }

    func testRouteKeyPrefixWithoutWindow(scene: CjguiComposableUiScene, event: InternalRendererPumpResult): ?CjguiKeyPrefix {
        if (isWindowOpen || sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || event.eventKind != 35u32) {
            return None
        }
        scenes.setFixtureInput(scene)
        return Some(keyInput.routePrefix(event))
    }

    func testDispatchPlainEvent35WithoutWindow(scene: CjguiComposableUiScene,
        event: InternalRendererPumpResult): CjguiKeyPumpOutcome {
        if (isWindowOpen || sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || event.eventKind != 35u32) {
            return CjguiKeyPumpOutcome(CjguiKeyPumpAction.StopPump)
        }
        scenes.setFixtureInput(scene)
        return keyInput.dispatchPlainEvent35(event, this)
    }

    func testRouteUnclaimedKeyWithoutWindow(scene: CjguiComposableUiScene,
        event: InternalRendererPumpResult, text: String): (Bool, Bool) {
        if (isWindowOpen || sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            event.eventKind != 35u32) { return (false, false) }
        scenes.setFixtureInput(scene)
        let resolved = keyInput.routePrefix(event)
        let prefix = CjguiKeyPrefix(resolved.kind, resolved.resolved, resolved.resolvedNavigate, text, resolved.nodeId,
            resolved.selectionStart, resolved.selectionEnd)
        return keyInput.dispatchUnclaimedNavigation(event, prefix)
    }

    func testSessionToken(): UInt64 { return sessionToken }

    func commandProbe(): CjguiWindowCommandProbe {
        return CjguiWindowCommandProbe(nativeLifetime, scenes, controller, commandState,
            candidateCancellation, focusPublication, caretInput, textBinding,
            contextMenu)
    }

    func nodeInputProbe(): CjguiWindowNodeInputProbe {
        return CjguiWindowNodeInputProbe(nativeLifetime, scenes, acceptedSemanticBindings, layerFocus,
            nodeInput, scrollState)
    }

    func compositionProbe(): CjguiWindowCompositionProbe {
        return CjguiWindowCompositionProbe(scenes, textBinding, composition, compositionDelivery)
    }

    func interactionProbe(): CjguiWindowInteractionProbe {
        return CjguiWindowInteractionProbe(scenes, nativeLifetime, inputFeedback, interactionPaint,
            animationDriver, hoverState, pressState, acceptedSemanticBindings, interactionStage, controller)
    }

    func projectionProbe(): CjguiWindowProjectionProbe {
        return CjguiWindowProjectionProbe(nativeLifetime, layoutPreparation, preparation, presentSettlement,
            refreshState, diagnostics, passMetrics)
    }

    func pointerProbe(): CjguiWindowPointerProbe {
        return CjguiWindowPointerProbe(pointerInput, pointerAccess, pointerCapture, capturedRangeInput,
            acceptedSemanticBindings, scrollState, scenes, nativeLifetime)
    }

    func closedProjectionProbe(): CjguiWindowClosedProjectionProbe {
        return CjguiWindowClosedProjectionProbe(nativeLifetime, projectionDeclaration, layoutPreparation,
            interactionPaint, projectionFailure, platformAppearance, projectionRevisions, identityRegistry,
            semanticPublication)
    }

    func testNativeDrainWithoutWindow(): ?(CjguiInputDrainOutcome, Bool, String) {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return None
        }
        let drained = inputDrain.consume(0u32, this)
        return Some((drained, eventSchedule.isDraining, nativeOutcome.failure))
    }

    func nativeControlProbe(): CjguiWindowNativeControlProbe {
        return CjguiWindowNativeControlProbe(nativeLifetime, sessionRetirement, nativeEvents)
    }

    func selectionInputProbe(): CjguiWindowSelectionInputProbe {
        return CjguiWindowSelectionInputProbe(nativeLifetime, scenes, selectionInput)
    }

    func focusProbe(): CjguiWindowFocusProbe {
        return CjguiWindowFocusProbe(projectedFocus, pageFocus, focusPublication, scenes,
            focusRequests, initialTextFocus, selectionRestore)
    }

    func modalFocusFixtureForTest(): CjguiWindowModalFocusFixture {
        return CjguiWindowModalFocusFixture(nativeLifetime, scenes, projectedFocus, focusPublication, identityRegistry,
            layerFocus, modalReturns, modalFocus, selectionRestoration, selectionRestore, textBinding, focusRequests,
            preparation, candidateCancellation)
    }

    /// Package-only probe：触发一次与事件循环尾部相同的交互绘制投影（含颜色过渡
    /// 目标同步），使被注入的交互状态真正进入投影。
    func testFinishInteractionAfterNewRefreshWithoutWindow(scene: CjguiComposableUiScene,
        consumedEpoch: ?Int64): Bool {
        if (isWindowOpen || sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        refreshState.requestRefresh()
        return finishAcceptedInteractionPaint(paintScene: scene, issuedVersion: scene.version,
            dataTransferBindings: ArrayList<CjguiComposableUiDataTransferBinding>(), nativeFrame: UInt64(scene.version),
            readbackCompleted: 0u8, consumedRequestEpoch: consumedEpoch)
    }

    func testRefreshInteractionPaint(): Bool { return refreshInteractionPaintIfNeeded() }

    /// Window probe. Re-present the accepted scene with a changed clear value and read native progress.
    public func testPresentEffectClear(alpha: Float64): Bool {
        if (!isWindowOpen || alpha < 0.0 || alpha > 1.0) {
            return false
        }
        let result = internalRendererPresentClear(sessionToken,
            CjguiInternalRendererClearColor(red: 0.08, green: 0.16, blue: 0.20, alpha: alpha))
        return result.status == CJGUI_INTERNAL_RENDERER_OK
    }

    /// Package-only probe：以显式毫秒推进本窗动画/颜色过渡，确定性测试用它驱动
    /// 同一 `advanceAnimations` 路径，而不依赖真实时钟。
    func testAdvanceAnimationsAtMs(ms: Float64): Bool { return advanceAnimationsAtMs(ms) }
}
