package cjgui

import std.env.*

/// Keeps the presentation text proxy attached to its accepted node and preserves
/// an admitted source command until its successor binding has been signed.
class CjguiWindowPresentationSurface {
    private let textBinding: CjguiWindowTextBinding
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication
    private let composition: CjguiWindowComposition
    private let projectedFocus: CjguiWindowFocusState
    private let focusPublication: CjguiWindowFocusPublication
    private let focusRegistration: CjguiWindowFocusRegistration
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let commandState: CjguiWindowCommandState
    private let caretInput: CjguiWindowCaretInput
    private let ownerHandoff: CjguiWindowOwnerHandoff

    init(textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, scenes: CjguiWindowScenePublication,
        composition: CjguiWindowComposition, projectedFocus: CjguiWindowFocusState,
        focusPublication: CjguiWindowFocusPublication, focusRegistration: CjguiWindowFocusRegistration,
        candidateCancellation: CjguiWindowCandidateCancellation, commandState: CjguiWindowCommandState,
        caretInput: CjguiWindowCaretInput, ownerHandoff: CjguiWindowOwnerHandoff) {
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
        this.composition = composition
        this.projectedFocus = projectedFocus
        this.focusPublication = focusPublication
        this.focusRegistration = focusRegistration
        this.candidateCancellation = candidateCancellation
        this.commandState = commandState
        this.caretInput = caretInput
        this.ownerHandoff = ownerHandoff
    }

    private var presentationRetireObservationCount: Int64 = 0

    func adopt(nodeId: Int64, resourceId: Int64,
        sceneVersion: Int64, value: String, start16: Int64, end16: Int64): Bool {
        if (textBinding.session.isNone() || !nativeLifetime.isOpen || sceneVersion != scenes.input.version ||
            start16 < 0 || end16 < start16) {
            return false
        }
        let node = scenes.input.resolvePointerTarget(nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, sceneVersion)
        if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            node.value != value || !node.style.pointerInteractive) {
            return false
        }
        candidateCancellation.cancel("presentation_selection")
        if (composition.hasActivePresentation()) {
            // 换焦点面即按精确 token 结束呈现面组合的 owner claim;窗口侧状态随后清零。
            if (let Some(session) <- textBinding.session) {
                session.cancelPresentationComposition()
            }
            let _ = composition.cancelNative(nativeLifetime)
            composition.retirePresentation()
        }
        let restored = internalRendererRestoreComposableSelection(nativeLifetime.sessionToken, nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, sceneVersion, value, start16, end16)
        if (restored[0] != CJGUI_INTERNAL_RENDERER_OK || restored[1] != start16 ||
            restored[2] != end16) {
            return false
        }
        // The native proxy and the window's accepted focus shadow must name
        // the same selection. A pointer move can put the proxy at UTF-16 zero
        // while recordProjectedFocus still remembers the focus-default end;
        // refusal recovery uses this shadow and would otherwise jump there.
        if (projectedFocus.nodeId == nodeId && projectedFocus.resourceId == resourceId &&
            projectedFocus.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            projectedFocus.recordSelection(restored[1], restored[2])
            focusPublication.refreshPageFocusBookmark(node)
            focusPublication.recordInteraction()
        }
        if (!textBinding.publishPresentationTarget(nativeLifetime, nativeOutcome, nodeId, resourceId, sceneVersion)) {
            return false
        }
        if (internalRendererInstalledRangeSupported() && textBinding.rangeDeltaDeliveryEnabled) {
            focusRegistration.preparePendingSourceHandoff()
        }
        return true
    }

    func release(): Unit {
        if (textBinding.presentation.nodeId < 0) {
            return
        }
        composition.retirePointerPresentationCommit()
        if (commandState.admittedTextCommandSerial != 0u64) {
            // The actual DOWN source has already been admitted by native and
            // the paired activation. Release the logical presentation binding
            // while retaining its source and finite owner prefix until this
            // command's real B installation signs the successor binding.
            textBinding.clearPresentation()
            focusRegistration.clearPendingSourceHandoff()
            return
        }
        ownerHandoff.retire("presentation_surface_released")
        if (caretInput.prefix().isSome()) { let _ = caretInput.finish(3u32, ownerHandoff) }
        // 解绑呈现面:组合按精确 token 结束(claim 不跨表面存活),native 同步取消。
        if (composition.hasActivePresentation()) {
            if (let Some(session) <- textBinding.session) {
                session.cancelPresentationComposition()
            }
            composition.retirePresentation()
        }
        let _ = composition.cancelNative(nativeLifetime)
        composition.retirePresentation()
        let released = textBinding.presentation
        textBinding.clearPresentation()
        // The released presentation can still be the window's focused node.
        // Without a parked owner responder this scene's empty-source restore is
        // the keyboard's landing point.
        if (!internalRendererOwnerHandoffSupported() && projectedFocus.nodeId == released.nodeId &&
            projectedFocus.resourceId == released.resourceId && projectedFocus.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            textBinding.notePresentationReleasedWithFocus(released.nodeId, released.resourceId, scenes.input.version)
        }
        focusRegistration.clearPendingSourceHandoff()
        textBinding.advanceNativeEpoch()
        textBinding.declareNative(nativeLifetime, nativeOutcome)
    }

    func reconcile(): Unit {
        if (textBinding.presentation.nodeId < 0) {
            return
        }
        let node = scenes.input.nodeForId(textBinding.presentation.nodeId)
        if (node.nodeId != textBinding.presentation.nodeId ||
            node.resourceId != textBinding.presentation.resourceId ||
            node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !node.isEnabled || !node.style.pointerInteractive) {
            if (node.nodeId != textBinding.presentation.nodeId && caretInput.hasParkedOwnerTextFocus(ownerHandoff)) { return }
            if (presentationRetireObservationCount < 8 && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                presentationRetireObservationCount += 1
                getStdOut().writeln("CJGUI_PRESENTATION_RETIRE mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                    "session=${nativeLifetime.sessionToken} scene=${scenes.input.version} binding=${textBinding.nativeEpoch} " +
                    "expected_node=${textBinding.presentation.nodeId} node=${node.nodeId} " +
                    "expected_resource=${textBinding.presentation.resourceId} resource=${node.resourceId} " +
                    "kind=${node.nodeKind} enabled=${node.isEnabled} pointer=${node.style.pointerInteractive} readonly=${node.isReadOnly} " +
                    "reason=${if (node.nodeId != textBinding.presentation.nodeId) { "node" } else if (node.resourceId != textBinding.presentation.resourceId) { "resource" } else if (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) { "kind" } else if (!node.isEnabled) { "disabled" } else { "pointer" }}")
                getStdOut().flush()
            }
            this.release()
        } else {
            textBinding.recordPresentationScene(scenes.input.version)
            // A scene swap changes the source installation lease even when
            // the preview text is identical. Arm the existing handoff against
            // this accepted scene before a native source click can arrive.
            let _ = focusRegistration.preparePendingSourceHandoff()
        }
    }

    func cancelComposition(): String {
        var hadMarked: Int32 = 0
        var returned: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_cancel_composition(nativeLifetime.sessionToken, inout hadMarked, inout returned)
        }
        return "status=${status} had_marked=${hadMarked} returned=${returned}"
    }

    func reanchor(newBaseText: String, replacementStart16: Int64,
        replacementLength16: Int64): CjguiCompositionReanchorReceipt {
        if (!nativeLifetime.isOpen) {
            return CjguiCompositionReanchorReceipt.refused(CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED)
        }
        let nodeId = if (textBinding.presentation.nodeId >= 0) {
            textBinding.presentation.nodeId
        } else {
            textBinding.surface.nodeId
        }
        let resourceId = if (textBinding.presentation.nodeId >= 0) {
            textBinding.presentation.resourceId
        } else {
            textBinding.surface.resourceId
        }
        let nodeKind = if (textBinding.presentation.nodeId >= 0) {
            CJGUI_COMPOSABLE_UI_TEXT
        } else {
            textBinding.surface.nodeKind
        }
        if (nodeId < 0 || resourceId < 0 || nodeKind < 0) {
            return CjguiCompositionReanchorReceipt.refused(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let reanchored = internalRendererReanchorComposition(nativeLifetime.sessionToken, nodeId, resourceId, nodeKind,
            scenes.input.version, newBaseText, replacementStart16, replacementLength16)
        if (reanchored[0] != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiCompositionReanchorReceipt.refused(reanchored[0])
        }
        return CjguiCompositionReanchorReceipt(true, reanchored[1], reanchored[2], reanchored[3],
            reanchored[4], reanchored[5], reanchored[0])
    }
}
