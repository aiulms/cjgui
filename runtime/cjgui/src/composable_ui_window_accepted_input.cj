package cjgui

import std.collection.*

/// Publishes the bindings and input leases of a picture the renderer has accepted.
class CjguiWindowAcceptedInput {
    private let scenes: CjguiWindowScenePublication
    private let bindings: CjguiWindowSemanticBindings
    private let scroll: CjguiWindowScrollState
    private let pointerInput: CjguiWindowPointerInput
    private let pointer: CjguiWindowPointerContext
    private let feedback: CjguiWindowInputFeedback
    private let schedule: CjguiWindowEventSchedule
    private let presentation: CjguiWindowPresentationSurface
    private let commands: CjguiWindowCommandState
    private let transfer: CjguiWindowDataTransferState
    private let ledger: CjguiComposableUiTransferLedger
    private let lifetime: CjguiWindowNativeLifetime

    init(scenes: CjguiWindowScenePublication, bindings: CjguiWindowSemanticBindings,
        scroll: CjguiWindowScrollState, pointerInput: CjguiWindowPointerInput,
        pointer: CjguiWindowPointerContext, feedback: CjguiWindowInputFeedback,
        schedule: CjguiWindowEventSchedule, presentation: CjguiWindowPresentationSurface,
        commands: CjguiWindowCommandState, transfer: CjguiWindowDataTransferState,
        ledger: CjguiComposableUiTransferLedger, lifetime: CjguiWindowNativeLifetime) {
        this.scenes = scenes
        this.bindings = bindings
        this.scroll = scroll
        this.pointerInput = pointerInput
        this.pointer = pointer
        this.feedback = feedback
        this.schedule = schedule
        this.presentation = presentation
        this.commands = commands
        this.transfer = transfer
        this.ledger = ledger
        this.lifetime = lifetime
    }

    func publishBindings(scene: CjguiComposableUiScene): Unit {
        bindings.publishAccepted(scene)
        scroll.publishAcceptedWheelBindings(scene)
    }

    func acceptRendered(root: CjguiComposableUiNode, paintScene: CjguiComposableUiScene,
        turns: CjguiWindowOwnerTurns): Unit {
        scenes.publishRendered(root, paintScene)
        let bindingSpan = turns.beginOwnerTracePhase(102u32)
        try {
            this.publishBindings(paintScene)
        } finally {
            turns.endOwnerTracePhase(102u32, bindingSpan)
        }
        scenes.acceptInput(paintScene)
    }

    func acceptPaint(scene: CjguiComposableUiScene): Unit {
        this.publishBindings(scene)
        scenes.acceptInput(scene)
    }

    func reconcilePointerFrame(): Unit {
        pointerInput.reconcilePointerCaptureAfterProjection(pointer)
        pointerInput.publishMacTextPointerBeginFrame(pointer)
        feedback.reconcilePressLeaseAfterProjection(schedule)
    }

    func publishFullFrameTransfers(dataBindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        paintScene: CjguiComposableUiScene, frame: Int64): Unit {
        transfer.replaceBindings(dataBindings)
        ledger.settleTransferSceneReceipts(lifetime.windowIdentity, dataBindings, paintScene.version, frame)
    }

    @When[os == "Windows"]
    func certifySliderBeforeParticipantCommit(): Unit {}

    @When[os != "Windows"]
    func certifySliderBeforeParticipantCommit(): Unit {
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointer) }
    }

    @When[os == "Windows"]
    func certifySliderAfterParticipantCommit(): Unit {
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointer) }
    }

    @When[os != "Windows"]
    func certifySliderAfterParticipantCommit(): Unit {}

    func publishInteraction(scene: CjguiComposableUiScene, dataBindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        frame: Int64, settledTicket: Bool): Unit {
        commands.adoptStagedCommandBindingsForCurrentScene()
        if (pointerInput.activeSliderCapture().isSome()) {
            pointerInput.certifyMacSliderCaptureAfterProjection(pointer)
        }
        this.reconcilePointerFrame()
        presentation.reconcile()
        transfer.replaceBindings(dataBindings)
        if (settledTicket) { ledger.settleTransferSceneReceipts(lifetime.windowIdentity, dataBindings, scene.version, frame) }
    }
}
