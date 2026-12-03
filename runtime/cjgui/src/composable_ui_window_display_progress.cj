package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.time.*

struct CjguiWindowDisplayObservation {
    let metalCompletionFrameIndex: Int64
    let metalFailureFrameIndex: Int64
    let metalGpuDurationMicros: Int64
    let overlayDrawnSceneVersion: Int64

    init(completion: Int64, failure: Int64, gpuDuration: Int64, overlay: Int64) {
        this.metalCompletionFrameIndex = completion
        this.metalFailureFrameIndex = failure
        this.metalGpuDurationMicros = gpuDuration
        this.overlayDrawnSceneVersion = overlay
    }
}

/// Accepted scene and native submission facts. The last copied renderer
/// receipt supplies display observations independently of scene acceptance.
class CjguiWindowDisplayProgressState {
    private var acceptedVersion: Int64 = 0
    private var submittedVersion: Int64 = -1
    private var submittedFrame: Int64 = -1
    private var nativeSubmission: ?CjguiComposableUiNativeSubmissionSnapshot = None
    private var observedMetalCompletionFrameIndex: Int64 = -1
    private var observedMetalFailureFrameIndex: Int64 = -1
    private var observedMetalGpuDurationMicros: Int64 = -1
    private var overlayDrawnSceneVersion: Int64 = -1
    var lastGeometry: CjguiSharedOperationWindowGeometry = CjguiSharedOperationWindowGeometry.unavailable()
    var effectSubmittedSceneVersion: Int64 = -1
    var effectSubmittedFrameIndex: Int64 = -1
    var effectSubmittedRadiusPoints: Int64 = 0
    var effectModeCode: UInt32 = 0u32
    var effectFallbackReasonCode: UInt32 = 0u32
    var effectCompletionCode: UInt32 = 0u32

    prop acceptedSceneVersion: Int64 { get() { return acceptedVersion } }
    prop submittedSceneVersion: Int64 { get() { return submittedVersion } }
    prop submittedFrameIndex: Int64 { get() { return submittedFrame } }
    prop lastFullSubmission: ?CjguiComposableUiNativeSubmissionSnapshot { get() { return nativeSubmission } }

    func acceptScene(version: Int64): Unit { acceptedVersion = version }

    func publishInteractionScene(version: Int64): Unit {
        acceptedVersion = version
        submittedVersion = version
    }

    func recordSubmittedFrame(index: Int64): Unit { submittedFrame = index }

    func clearSubmittedScene(): Unit { submittedVersion = -1 }

    func clearFullSubmissionSnapshot(): Unit { nativeSubmission = None }

    func recordFullSubmission(version: Int64, frame: Int64, metrics: CjguiWindowPassMetrics): Unit {
        submittedVersion = version
        submittedFrame = frame
        metrics.incrementNativeSubmissionCount()
        nativeSubmission = Some(CjguiComposableUiNativeSubmissionSnapshot(MonoTime.now(), acceptedVersion,
            submittedVersion, metrics.nativeSubmissions()))
    }

    /// Restore what a freshly created state holds. The per-session reset paths
    /// (construction, projection-policy start, post-destroy retirement) never
    /// restored the observed geometry, so `lastGeometry` keeps its last value
    /// unless a caller explicitly asks for it with `resetGeometry`.
    func reset(resetGeometry!: Bool = false): Unit {
        observedMetalCompletionFrameIndex = -1
        observedMetalFailureFrameIndex = -1
        observedMetalGpuDurationMicros = -1
        overlayDrawnSceneVersion = -1
        if (resetGeometry) {
            lastGeometry = CjguiSharedOperationWindowGeometry.unavailable()
        }
        effectSubmittedSceneVersion = -1
        effectSubmittedFrameIndex = -1
        effectSubmittedRadiusPoints = 0
        effectModeCode = 0u32
        effectFallbackReasonCode = 0u32
        effectCompletionCode = 0u32
    }

    /// Copy this published committed effect decision and geometry. The
    /// recorded codes stay monotonic inputs to the projection below; they are
    /// never a readiness claim.
    func applyDisplayProgress(progress: InternalRendererComposableDisplayProgressResult): Unit {
        if (progress.submittedFrameIndex > 0u64) {
            submittedFrame = Int64(progress.submittedFrameIndex)
        }
        if (progress.observedMetalCompletionFrameIndex > 0u64) {
            observedMetalCompletionFrameIndex = Int64(progress.observedMetalCompletionFrameIndex)
        }
        if (progress.observedMetalFailureFrameIndex > 0u64) {
            observedMetalFailureFrameIndex = Int64(progress.observedMetalFailureFrameIndex)
        }
        observedMetalGpuDurationMicros = progress.observedMetalGpuDurationMicros
        if (progress.overlayDrawnProjectionVersion > 0u64) {
            overlayDrawnSceneVersion = Int64(progress.overlayDrawnProjectionVersion)
        }
        effectSubmittedSceneVersion = if (progress.effectSubmittedSceneVersion > 0u64) {
            Int64(progress.effectSubmittedSceneVersion)
        } else {
            -1
        }
        effectSubmittedFrameIndex = if (progress.effectSubmittedFrameIndex > 0u64) {
            Int64(progress.effectSubmittedFrameIndex)
        } else {
            -1
        }
        effectSubmittedRadiusPoints = Int64(progress.effectRequestedRadiusPoints)
        effectModeCode = progress.effectMode
        effectFallbackReasonCode = progress.effectFallbackReason
        effectCompletionCode = progress.effectCompletion
        lastGeometry = cjguiWindowGeometryFromDisplayProgress(progress)
    }

    func recordReadback(frameIndex: Int64): Unit {
        observedMetalCompletionFrameIndex = frameIndex
    }

    func observation(): CjguiWindowDisplayObservation {
        return CjguiWindowDisplayObservation(observedMetalCompletionFrameIndex, observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros, overlayDrawnSceneVersion)
    }
}

/// Project the copied native display-progress geometry. `committed` describes
/// the last submitted frame only; it is not a claim about display.
func cjguiWindowGeometryFromDisplayProgress(progress: InternalRendererComposableDisplayProgressResult):
    CjguiSharedOperationWindowGeometry {
    let geometry = progress.geometry
    let committed = progress.submittedFrameIndex > 0u64 && geometry.submittedBackingScale > 0.0
    return CjguiSharedOperationWindowGeometry("available", geometry.currentPointWidth,
        geometry.currentPointHeight, geometry.currentBackingScale, Int64(geometry.currentDrawableWidthPixels),
        Int64(geometry.currentDrawableHeightPixels), Int64(geometry.currentGeometryRevision),
        if (committed) {
            "committed"
        } else {
            "none"
        }, if (committed) {
            geometry.submittedPointWidth
        } else {
            0.0
        }, if (committed) {
            geometry.submittedPointHeight
        } else {
            0.0
        }, if (committed) {
            geometry.submittedBackingScale
        } else {
            0.0
        }, if (committed) {
            Int64(geometry.submittedDrawableWidthPixels)
        } else {
            0
        }, if (committed) {
            Int64(geometry.submittedDrawableHeightPixels)
        } else {
            0
        }, if (committed) {
            Int64(geometry.submittedGeometryRevision)
        } else {
            -1
        }, if (committed) {
            Int64(geometry.submittedSceneVersion)
        } else {
            -1
        }, if (committed) {
            Int64(progress.submittedFrameIndex)
        } else {
            -1
        })
}

/// Inactive windows publish one fixed shape: no scene, no geometry, and the
/// first startup failure named instead of a later teardown status.
func cjguiInactiveWindowProgress(firstStartupFailure: String, lastNativeFailure: String,
    pendingRefreshReason: String, interactionVersion: Int64): CjguiSharedOperationWindowProgress {
    let failure = if (firstStartupFailure != "none") {
        firstStartupFailure
    } else {
        lastNativeFailure
    }
    let pending = if (firstStartupFailure != "none") {
        "start_${firstStartupFailure}"
    } else {
        pendingRefreshReason
    }
    return CjguiSharedOperationWindowProgress(false, 0, -1, "unavailable", "", 0, -1, -1, -1, -1, -1, -1,
        pending, failure, interactionVersion, "none", false, 0, 0, "none")
}

/// Compact active observation. It reads the accepted scene, the copied native
/// background/appearance snapshot and the effect observation; it never builds a
/// scene tree, emits field values or resource IDs, and never requests a
/// refresh.
func cjguiActiveWindowProgress(renderedScene: CjguiComposableUiScene, sessionToken: UInt64,
    windowSessionIdentity: String, acceptedSceneVersion: Int64, submittedSceneVersion: Int64,
    submittedFrameIndex: Int64, observation: CjguiWindowDisplayObservation, pendingRefreshReason: String,
    lastNativeFailure: String, interactionVersion: Int64, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64, focusedSelectionStart: Int64, focusedSelectionEnd: Int64, activeLayerId: String,
    acceptedWindowBackgroundToken: String, displayEffects: CjguiWindowDisplayProgressState,
    diagnostics: CjguiWindowDiagnostics): CjguiSharedOperationWindowProgress {
    let focused = renderedScene.nodeForId(focusedNodeId)
    let hasLiveFocusedIdentity = focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
        focused.nodeKind == focusedNodeKind
    // Three DIFFERENT facts, never collapsed: nothing focused, a live focus,
    // and a focus whose accepted identity can no longer be confirmed. The last
    // one must not publish the stale control id, and must not pretend the
    // window is simply unfocused.
    let focusState = if (focusedNodeId <= 0) {
        CJGUI_WINDOW_FOCUS_STATE_UNFOCUSED
    } else if (hasLiveFocusedIdentity) {
        CJGUI_WINDOW_FOCUS_STATE_VALID
    } else {
        CJGUI_WINDOW_FOCUS_STATE_UNKNOWN
    }
    let focusedControlId = if (hasLiveFocusedIdentity) {
        focused.semanticId
    } else {
        "none"
    }
    let hasTextSelection = hasLiveFocusedIdentity && (focused.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
        focused.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT || focused.nodeKind ==
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    var viewportFacts = ArrayList<String>()
    var effectRequestedRadiusPoints: Int64 = 0
    for (node in renderedScene.nodes()) {
        if (let Some(group) <- node.style.effectGroup) {
            if (group.backdropBlurRadiusPoints > 0) {
                effectRequestedRadiusPoints = group.backdropBlurRadiusPoints
            }
        }
        if (node.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            continue
        }
        if (viewportFacts.size >= 4) {
            break
        }
        if (let Some(viewport) <- node.scrollViewport) {
            let pending = if (viewport.hasPendingRequest()) {
                1
            } else {
                0
            }
            viewportFacts.add(
                "WINDOW_VIEWPORT ${node.semanticId} offset=${viewport.offset()} " +
                    "accepted=${viewport.acceptedOffset()} content=${viewport.contentExtent()} " +
                    "viewport=${viewport.viewportExtent()} pending=${pending} solves=${viewport.acceptedSolveCount()}")
        }
    }
    let effectMode = if (displayEffects.effectModeCode == 1u32) {
        "none"
    } else if (displayEffects.effectModeCode == 2u32) {
        "blurred"
    } else if (displayEffects.effectModeCode == 3u32) {
        "unblurred"
    } else {
        "unavailable"
    }
    let effectFallbackReason = if (displayEffects.effectFallbackReasonCode == 1u32) {
        "not_requested"
    } else if (displayEffects.effectFallbackReasonCode == 2u32) {
        "empty_roi"
    } else if (displayEffects.effectFallbackReasonCode == 3u32) {
        "non_opaque_clear"
    } else if (displayEffects.effectFallbackReasonCode == 4u32) {
        "kernel_limit"
    } else if (displayEffects.effectFallbackReasonCode == 5u32) {
        "resource_budget"
    } else if (displayEffects.effectFallbackReasonCode == 6u32) {
        "allocation_failed"
    } else if (displayEffects.effectFallbackReasonCode == 7u32) {
        "pipeline_unavailable"
    } else if (displayEffects.effectFallbackReasonCode == 8u32) {
        "encode_failed"
    } else {
        "none"
    }
    let effectCompletion = if (displayEffects.effectCompletionCode == 1u32) {
        "pending"
    } else if (displayEffects.effectCompletionCode == 2u32) {
        "succeeded"
    } else if (displayEffects.effectCompletionCode == 3u32) {
        "failed"
    } else {
        "unavailable"
    }
    // The native host owns environment changes and GPU completion. Query
    // its copied scalar snapshot without asking for a render or retry.
    let backgroundResult = internalRendererWindowBackgroundSnapshot(sessionToken)
    let background = backgroundResult.snapshot
    let backgroundReadable = backgroundResult.status == CJGUI_INTERNAL_RENDERER_OK
    // The requested value is the scene-accepted declaration. Native stage
    // may already hold the next candidate while the old scene is visible.
    let backgroundRequested = acceptedWindowBackgroundToken
    let backgroundBackend = if (backgroundReadable && background.backend == 1u32) {
        "appkit_behind_window"
    } else {
        "unavailable"
    }
    let backgroundActual = if (!backgroundReadable) {
        "unavailable"
    } else if (background.actualMode == 1u32) {
        "system_host_installed"
    } else if (background.actualMode == 2u32) {
        "opaque_fallback"
    } else {
        "opaque"
    }
    let backgroundReason = if (!backgroundReadable) {
        "backend_unavailable"
    } else if (background.fallbackReason == 0u32) {
        "not_requested"
    } else if (background.fallbackReason == 2u32) {
        "reduce_transparency"
    } else if (background.fallbackReason == 3u32) {
        "unsupported"
    } else if (background.fallbackReason == 4u32) {
        "material_prepare_failed"
    } else if (background.fallbackReason == 5u32) {
        "host_apply_failed"
    } else if (background.fallbackReason == 6u32) {
        "render_failed"
    } else {
        "none"
    }
    let backgroundCompletion = if (!backgroundReadable) {
        "unavailable"
    } else if (background.completion == 1u32) {
        "succeeded"
    } else if (background.completion == 2u32) {
        "failed"
    } else {
        "pending"
    }
    let backgroundColorScheme = if (!backgroundReadable) {
        "unavailable"
    } else if (background.colorScheme == 1u32) {
        CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_LIGHT
    } else if (background.colorScheme == 2u32) {
        CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_DARK
    } else {
        "unavailable"
    }
    let windowWorkload = diagnostics.progressWorkload(sessionToken)
    return CjguiSharedOperationWindowProgress(
        true,
        renderedScene.version,
        submittedSceneVersion,
        "unavailable",
        windowSessionIdentity,
        acceptedSceneVersion,
        submittedSceneVersion,
        submittedFrameIndex,
        observation.metalCompletionFrameIndex,
        observation.metalFailureFrameIndex,
        observation.metalGpuDurationMicros,
        observation.overlayDrawnSceneVersion,
        pendingRefreshReason,
        lastNativeFailure,
        interactionVersion,
        focusedControlId,
        hasTextSelection,
        if (hasTextSelection) {
            focusedSelectionStart
        } else {
            0
        },
        if (hasTextSelection) {
            focusedSelectionEnd
        } else {
            0
        },
        activeLayerId,
        focusState: focusState,
        geometry: displayEffects.lastGeometry,
        workload: windowWorkload,
        viewportFacts: viewportFacts,
        effectIdentity: if (effectRequestedRadiusPoints > 0) { "root_backdrop" } else { "none" },
        effectRequestedRadiusPoints: effectRequestedRadiusPoints,
        effectSubmittedSceneVersion: displayEffects.effectSubmittedSceneVersion,
        effectSubmittedFrameIndex: displayEffects.effectSubmittedFrameIndex,
        effectSubmittedRadiusPoints: displayEffects.effectSubmittedRadiusPoints,
        effectSubmittedMode: effectMode,
        effectFallbackReason: effectFallbackReason,
        effectCompletion: effectCompletion,
        windowBackgroundRequested: backgroundRequested,
        windowBackgroundBackend: backgroundBackend,
        windowBackgroundActual: backgroundActual,
        windowBackgroundFallbackReason: backgroundReason,
        windowBackgroundAcceptedSceneVersion: if (backgroundReadable) {
            Int64(background.acceptedSceneVersion)
        } else {
            -1
        },
        windowBackgroundFrameIndex: if (backgroundReadable) { Int64(background.frameIndex) } else { -1 },
        windowBackgroundRequestRevision: if (backgroundReadable) { Int64(background.requestRevision) } else { 0 },
        windowBackgroundEnvironmentRevision: if (backgroundReadable) {
            Int64(background.environmentRevision)
        } else {
            0
        },
        windowBackgroundObservationRevision: if (backgroundReadable) {
            Int64(background.observationRevision)
        } else {
            0
        },
        windowBackgroundCompletion: backgroundCompletion,
        windowBackgroundReduceTransparency: backgroundReadable && background.reduceTransparency != 0u32,
        windowBackgroundActive: backgroundReadable && background.windowActive != 0u32,
        windowBackgroundColorScheme: backgroundColorScheme
    )
}

/// Reads the published frame at the point a consumer asks for its projection or progress.
class CjguiWindowFrameObservation {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let displayEffects: CjguiWindowDisplayProgressState
    private let passMetrics: CjguiWindowPassMetrics
    private let projectedFocus: CjguiWindowFocusState
    private let focusPublication: CjguiWindowFocusPublication
    private let refreshState: CjguiWindowRefreshState
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let startup: CjguiWindowStartupProgress
    private let layerFocus: CjguiWindowLayerFocus
    private let windowBackground: CjguiWindowBackgroundState
    private let diagnostics: CjguiWindowDiagnostics

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        displayEffects: CjguiWindowDisplayProgressState, passMetrics: CjguiWindowPassMetrics,
        projectedFocus: CjguiWindowFocusState, focusPublication: CjguiWindowFocusPublication,
        refreshState: CjguiWindowRefreshState, nativeOutcome: CjguiWindowNativeOutcome,
        startup: CjguiWindowStartupProgress, layerFocus: CjguiWindowLayerFocus,
        windowBackground: CjguiWindowBackgroundState, diagnostics: CjguiWindowDiagnostics) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.displayEffects = displayEffects
        this.passMetrics = passMetrics
        this.projectedFocus = projectedFocus
        this.focusPublication = focusPublication
        this.refreshState = refreshState
        this.nativeOutcome = nativeOutcome
        this.startup = startup
        this.layerFocus = layerFocus
        this.windowBackground = windowBackground
        this.diagnostics = diagnostics
    }

    func windowProjection(): CjguiSharedOperationWindowProjection {
        if (!nativeLifetime.isOpen || scenes.rendered.version <= 0) {
            return CjguiSharedOperationWindowProjection.inactive()
        }
        observeDisplayProgress(154u32)
        // 投影主体归 CjguiWindowPassMetrics：指标只从同一对象读取，因此投影里
        // 报出的计数不可能与产生它的通过不一致。
        return passMetrics.buildWindowProjection(scenes.root, scenes.rendered, projectedFocus.nodeId, projectedFocus.resourceId,
            projectedFocus.nodeKind, projectedFocus.selectionStart, projectedFocus.selectionEnd, displayEffects.submittedSceneVersion,
            nativeLifetime.windowIdentity, displayEffects.acceptedSceneVersion, displayEffects.submittedFrameIndex, displayEffects.observation(),
            refreshState.reason, nativeOutcome.failure)
    }

    func windowProgress(): CjguiSharedOperationWindowProgress {
        if (!nativeLifetime.isOpen || scenes.rendered.version <= 0) {
            return cjguiInactiveWindowProgress(startup.failure, nativeOutcome.failure, refreshState.reason,
                focusPublication.revision)
        }
        observeDisplayProgress(155u32)
        return cjguiActiveWindowProgress(scenes.rendered, nativeLifetime.sessionToken, nativeLifetime.windowIdentity, displayEffects.acceptedSceneVersion,
            displayEffects.submittedSceneVersion, displayEffects.submittedFrameIndex, displayEffects.observation(),
            refreshState.reason, nativeOutcome.failure, focusPublication.revision, projectedFocus.nodeId, projectedFocus.resourceId,
            projectedFocus.nodeKind, projectedFocus.selectionStart, projectedFocus.selectionEnd, layerFocus.topNonInlineLayer(),
            windowBackground.acceptedToken(), displayEffects, diagnostics)
    }

    func observeDisplayProgress(caller: UInt32) {
        cjguiOwnerTraceBoundary(nativeLifetime.sessionToken, 0u64, caller, 0u32, 75u32, 0u64, UInt64.Max)
        let progress = internalRendererPublishedComposableDisplayProgress(nativeLifetime.sessionToken, UInt64(scenes.rendered.version))
        if (progress.status != CJGUI_INTERNAL_RENDERER_OK) {
            return
        }
        displayEffects.applyDisplayProgress(progress)
    }
}

/// Publishes confirmed frame, owner and viewport revisions. A renderer receipt
/// retires only the refresh epoch consumed by its own submission.
class CjguiWindowFramePublication {
    private let displayEffects: CjguiWindowDisplayProgressState
    private let passMetrics: CjguiWindowPassMetrics
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let refreshState: CjguiWindowRefreshState
    private let windowBackground: CjguiWindowBackgroundState
    private let platformAppearance: CjguiWindowPlatformAppearance
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication

    init(displayEffects: CjguiWindowDisplayProgressState, passMetrics: CjguiWindowPassMetrics,
        projectionRevisions: CjguiWindowProjectionRevisions, refreshState: CjguiWindowRefreshState,
        windowBackground: CjguiWindowBackgroundState, platformAppearance: CjguiWindowPlatformAppearance,
        inputLinkTrace: CjguiWindowInputLinkTracer, nativeLifetime: CjguiWindowNativeLifetime,
        identityRegistry: CjguiComposableUiIdentityRegistry, nativeOutcome: CjguiWindowNativeOutcome,
        scenes: CjguiWindowScenePublication) {
        this.displayEffects = displayEffects
        this.passMetrics = passMetrics
        this.projectionRevisions = projectionRevisions
        this.refreshState = refreshState
        this.windowBackground = windowBackground
        this.platformAppearance = platformAppearance
        this.inputLinkTrace = inputLinkTrace
        this.nativeLifetime = nativeLifetime
        this.identityRegistry = identityRegistry
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
    }

    func publishFullFrame(paintScene: CjguiComposableUiScene, frameIndex: Int64, readbackCompleted: UInt8,
        windowBackgroundToken: String, windowBackgroundColorScheme: UInt32): Unit {
        displayEffects.acceptScene(paintScene.version)
        platformAppearance.promoteAcceptedAccent(displayEffects.acceptedSceneVersion)
        windowBackground.adoptAccepted(windowBackgroundToken, windowBackgroundColorScheme)
        displayEffects.recordFullSubmission(paintScene.version, frameIndex, passMetrics)
        if (readbackCompleted != 0u8) {
            displayEffects.recordReadback(frameIndex)
        }
    }

    func commitFullProjection(declaredVersion: Int64, candidateBusinessOwnerRevision: Int64,
        paintScene: CjguiComposableUiScene, frameIndex: Int64, viewportResizeVersion: UInt64,
        viewportResourceCompletionVersion: UInt64, consumedRequestEpoch: Int64): Unit {
        projectionRevisions.recordAcceptedOwner(declaredVersion, candidateBusinessOwnerRevision)
        inputLinkTrace.acceptedIfTarget(nativeLifetime.sessionToken, consumedRequestEpoch, paintScene.version, frameIndex)
        if (inputLinkTrace.isActive()) {
            inputLinkTrace.trace("accepted", "declared=${declaredVersion} request_consumed=${consumedRequestEpoch} request_current=${refreshState.epoch} " +
                "scene=${paintScene.version} frame=${frameIndex}", nativeLifetime.sessionToken)
        }
        projectionRevisions.recordAcceptedViewport(viewportResizeVersion, viewportResourceCompletionVersion)
        refreshState.settleAccepted(consumedRequestEpoch)
        identityRegistry.commitCandidate()
    }

    func recordInteractionReceipt(scene: CjguiComposableUiScene, nativeFrame: UInt64, readbackCompleted: UInt8,
        consumedEpoch: ?Int64): Unit {
        if (inputLinkTrace.isActive()) {
            let consumed = match (consumedEpoch) { case Some(epoch) => epoch.toString(); case None => "unknown" }
            let frame = if (consumedEpoch.isSome()) { Int64(nativeFrame).toString() } else { nativeFrame.toString() }
            inputLinkTrace.trace("accepted", "declared=unknown declared_base=${projectionRevisions.acceptedUiVersion} " +
                "request_consumed=${consumed} request_current=${refreshState.epoch} " +
                "base_scene=${scenes.previousInput.version} scene=${scene.version} frame=${frame} kind=interaction", nativeLifetime.sessionToken)
        }
        passMetrics.incrementNativeSubmissionCount()
        if (readbackCompleted != 0u8) { displayEffects.recordReadback(Int64(nativeFrame)) }
        nativeOutcome.recordFailure(if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            nativeStatusReason(nativeOutcome.status)
        } else { "none" })
    }
}
