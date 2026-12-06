package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*

struct CjguiWindowDiagnosticSceneFacts {
    let sessionToken: UInt64
    let isWindowOpen: Bool
    let renderedScene: CjguiComposableUiScene
    let windowSessionIdentity: String
    let submittedSceneVersion: Int64
    let submittedFrameIndex: Int64
    let observedMetalCompletionFrameIndex: Int64
    let observedMetalFailureFrameIndex: Int64
    let observedMetalGpuDurationMicros: Int64
    let buildPassCount: Int64
    let layoutPassCount: Int64
    let nativeSubmissionCount: Int64
    let lastGeometry: CjguiSharedOperationWindowGeometry

    init(sessionToken: UInt64, isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
        windowSessionIdentity: String, submittedSceneVersion: Int64, submittedFrameIndex: Int64,
        observedMetalCompletionFrameIndex: Int64, observedMetalFailureFrameIndex: Int64, observedMetalGpuDurationMicros: Int64,
        buildPassCount: Int64, layoutPassCount: Int64, nativeSubmissionCount: Int64,
        lastGeometry: CjguiSharedOperationWindowGeometry) {
        this.sessionToken = sessionToken
        this.isWindowOpen = isWindowOpen
        this.renderedScene = renderedScene
        this.windowSessionIdentity = windowSessionIdentity
        this.submittedSceneVersion = submittedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
        this.observedMetalCompletionFrameIndex = observedMetalCompletionFrameIndex
        this.observedMetalFailureFrameIndex = observedMetalFailureFrameIndex
        this.observedMetalGpuDurationMicros = observedMetalGpuDurationMicros
        this.buildPassCount = buildPassCount
        this.layoutPassCount = layoutPassCount
        this.nativeSubmissionCount = nativeSubmissionCount
        this.lastGeometry = lastGeometry
    }
}

struct CjguiWindowDiagnosticCostFacts {
    let turn: UInt64
    let sourceSceneVersion: Int64
    let measurementCalls: Int64
    let layoutHits: Int64
    let layoutReplayed: Int64

    init(turn: UInt64, sourceSceneVersion: Int64, measurementCalls: Int64,
        layoutHits: Int64, layoutReplayed: Int64) {
        this.turn = turn
        this.sourceSceneVersion = sourceSceneVersion
        this.measurementCalls = measurementCalls
        this.layoutHits = layoutHits
        this.layoutReplayed = layoutReplayed
    }
}

/// Owns developer observation for one window. The window publishes scene and
/// display facts, and this owner never requests work on the accepted window.
class CjguiWindowDiagnostics {
    private var diagnosticOverlayOptions: CjguiComposableUiDiagnosticOverlayOptions = CjguiComposableUiDiagnosticOverlayOptions(false)
    private var diagnosticOverlayStatus: String = "disabled"
    private var workloadDiagnosticsEnabled: Bool = false
    private var workloadDiagnosticsStatus: String = "disabled"
    private var timingDiagnosticsEnabled: Bool = false
    private var timingDiagnosticsStatus: String = "disabled"
    private var workloadAttemptBaseValid: Bool = false
    private var workloadAttemptBase: CjguiInternalRendererWorkloadAttemptCounts = CjguiInternalRendererWorkloadAttemptCounts()
    private var workloadLastResult: String = "none"
    // Default-off observations with a bounded number of changed signatures.
    private let projectionGateTraceSignatures = HashMap<String, String>()
    private var projectionGateTraceCount: Int64 = 0
    // Candidate write and tab binding diagnostics share the opt-in switch.
    private var sceneWritesTraced = false
    private var tabBindingRows: Int64 = 0
    private var refreshCostRows: Int64 = 0
    private var refreshCostBeginNs: UInt64 = 0u64
    private var refreshCostBeginTurn: UInt64 = UInt64.Max
    private var workloadLastNodeWrites: Int64 = -1
    private var workloadLastNodeClones: Int64 = -1
    private var workloadLastNodeAllocations: Int64 = -1
    private var workloadLastTextLayoutPreparations: Int64 = -1
    private var workloadLastImageDecodeStarts: Int64 = -1
    private var lastRefreshTiming: CjguiComposableUiRefreshTiming = CjguiComposableUiRefreshTiming()
    private var timingAttemptActive: Bool = false
    private var lastLayoutIssue = ""
    private var totalBuildNanoseconds: Int64 = 0
    private var totalLayoutNanoseconds: Int64 = 0
    private var totalNativeStageAndSubmitNanoseconds: Int64 = 0

    func sceneWriteTraceEnabled(): Bool { return sceneWritesTraced }

    func setSceneWriteTrace(enabled: Bool): Unit {
        sceneWritesTraced = enabled
        tabBindingRows = 0
    }

    func disableSceneWriteTrace(): Unit { sceneWritesTraced = false }

    func traceTabsCandidateTree(node: CjguiComposableUiNode): Int64 {
        if (!sceneWritesTraced) { return tabBindingRows }
        tabBindingRows = appendTabsCandidateTree(node, tabBindingRows)
        return tabBindingRows
    }

    func traceTabsCandidateScene(phase: String, scene: CjguiComposableUiScene,
        input: CjguiComposableUiScene, press: CjguiWindowPressState,
        bindings: CjguiWindowSemanticBindings): Unit {
        tabBindingRows = appendTabsCandidateScene(phase, scene, input, press, bindings, tabBindingRows)
    }

    func traceTabsPointerEvent(event: InternalRendererPumpResult, input: CjguiComposableUiScene,
        press: CjguiWindowPressState, bindings: CjguiWindowSemanticBindings): Unit {
        tabBindingRows = appendTabsPointerEvent(event, input, press, bindings, tabBindingRows)
    }

    /// Bounded (exactly 256 rows) tabs binding trace over one candidate tree. The
    /// updated count is returned instead of stored so the walk stays closure-free
    /// and allocates nothing but the printed line.
    private func appendTabsCandidateTree(node: CjguiComposableUiNode, traceCount: Int64): Int64 {
        if (traceCount >= 256) { return traceCount }
        var count = traceCount
        if (let Some(state) <- node.tabsState) {
            count += 1
            println("CJGUI_TABS_BINDING phase=clone node=${node.nodeId} owner=${state.viewStateIdentity()} " +
                "page=${node.tabsPageKey} active=${state.activeKey()}")
        }
        for (child in node.children()) { count = appendTabsCandidateTree(child, count) }
        return count
    }

    /// Bounded tabs binding trace over one projected scene. The candidate epoch is
    /// derived from the same accepted-binding table and candidate version the
    /// window publishes, never by promoting the candidate first.
    private func appendTabsCandidateScene(phase: String, scene: CjguiComposableUiScene,
        nativeInputScene: CjguiComposableUiScene, pressState: CjguiWindowPressState,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, traceCount: Int64): Int64 {
        var count = traceCount
        for (node in scene.nodes()) {
            if (count >= 256) { return count }
            if (node.isTabTitle()) {
                let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
                let input = nativeInputScene.nodeForId(node.nodeId)
                let inputOwner = if (let Some(state) <- input.tabsState) { state.viewStateIdentity() } else { 0 }
                let (leaseEpoch, leaseValid) = pressState.leaseObservation()
                count += 1
                println("CJGUI_TABS_BINDING phase=${phase} node=${node.nodeId} owner=${owner} page=${node.tabsPageKey} " +
                    "input_owner=${inputOwner} current_epoch=${acceptedSemanticBindings.currentEpoch(input)} " +
                    "candidate_epoch=${acceptedSemanticBindings.candidateEpoch(node, scene.version)} lease_epoch=${leaseEpoch} " +
                    "lease_valid=${leaseValid} scene=${scene.version} input_scene=${nativeInputScene.version}")
            }
        }
        return count
    }

    /// Bounded tabs binding trace for one real pointer event. It observes the
    /// accepted scene only; no input is fetched, replayed or authorized.
    private func appendTabsPointerEvent(event: InternalRendererPumpResult,
        nativeInputScene: CjguiComposableUiScene, pressState: CjguiWindowPressState,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, traceCount: Int64): Int64 {
        if (traceCount >= 256) { return traceCount }
        let node = nativeInputScene.nodeForId(Int64(event.nodeId))
        if (!node.isTabTitle()) { return traceCount }
        let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
        let (leaseEpoch, leaseValid) = pressState.leaseObservation()
        println("CJGUI_TABS_POINTER kind=${event.eventKind} node=${node.nodeId} owner=${owner} " +
            "press_seq=${event.bindingEpoch} event_accepted_epoch=${event.acceptedBindingEpoch} " +
            "current_epoch=${acceptedSemanticBindings.currentEpoch(node)} lease_epoch=${leaseEpoch} lease_valid=${leaseValid}")
        return traceCount + 1
    }

    func hasProjectionGateTraceCapacity(): Bool { return projectionGateTraceCount < 96 }

    /// Check the live signature after the window has sampled the controller.
    func traceProjectionGateIfChanged(reason: String, state: String): Unit {
        if ((projectionGateTraceSignatures.get(reason) ?? "") == state) { return }
        projectionGateTraceSignatures.add(reason, state)
        projectionGateTraceCount += 1
        getStdOut().writeln("CJGUI_PROJECTION_GATE ${state}")
        getStdOut().flush()
    }

    func resetForOpen(): Unit {
        diagnosticOverlayOptions = CjguiComposableUiDiagnosticOverlayOptions(false)
        diagnosticOverlayStatus = "disabled"
        workloadDiagnosticsEnabled = false
        workloadDiagnosticsStatus = "disabled"
        workloadAttemptBaseValid = false
        workloadAttemptBase = CjguiInternalRendererWorkloadAttemptCounts()
        workloadLastResult = "none"
        workloadLastNodeWrites = -1
        workloadLastNodeClones = -1
        workloadLastNodeAllocations = -1
        workloadLastTextLayoutPreparations = -1
        workloadLastImageDecodeStarts = -1
        lastRefreshTiming = CjguiComposableUiRefreshTiming()
        timingAttemptActive = false
        totalBuildNanoseconds = 0
        totalLayoutNanoseconds = 0
        totalNativeStageAndSubmitNanoseconds = 0
    }

    func settings(): (Bool, Bool) { return (workloadDiagnosticsEnabled, timingDiagnosticsEnabled) }
    func timingEnabled(): Bool { return timingDiagnosticsEnabled }
    func attemptActive(): Bool { return timingAttemptActive }
    func resetTiming(): Unit { lastRefreshTiming = CjguiComposableUiRefreshTiming() }

    // A refusal before layout cannot report a prior candidate's clip or depth.
    func beginLayoutCandidate(): Unit {
        resetTiming()
        lastLayoutIssue = ""
    }

    func noteLayoutCandidate(scene: CjguiComposableUiScene): ?String {
        if (scene.isValid()) {
            lastLayoutIssue = ""
            return None
        }
        lastLayoutIssue = scene.layoutDiagnostic()
        return Some(if (scene.layoutError().size > 0) { scene.layoutError() } else { "invalid_scene" })
    }

    func candidateLayoutIssue(): String { return lastLayoutIssue }

    func paintResolutionNanoseconds(): Int64 { return lastRefreshTiming.interactionPaintResolutionNanoseconds }
    func paintComparisonNanoseconds(): Int64 { return lastRefreshTiming.interactionPaintComparisonNanoseconds }
    func testTiming(): CjguiComposableUiRefreshTiming { return lastRefreshTiming }
    func recordLayoutNanoseconds(value: Int64): Unit { lastRefreshTiming.layoutNanoseconds = value }
    func recordBuildNanoseconds(value: Int64): Unit { lastRefreshTiming.buildNanoseconds = value }
    func recordIdentityResolutionNanoseconds(value: Int64): Unit { lastRefreshTiming.identityResolutionNanoseconds = value }
    func recordCandidateCloneNanoseconds(value: Int64): Unit { lastRefreshTiming.candidateCloneNanoseconds = value }
    func recordParticipantPreparationNanoseconds(value: Int64): Unit { lastRefreshTiming.participantPreparationNanoseconds = value }
    func recordCandidateNodeCount(value: Int64): Unit { lastRefreshTiming.candidateNodeCount = value }
    func recordIdentityCandidatePrepareNanoseconds(value: Int64): Unit { lastRefreshTiming.identityCandidatePrepareNanoseconds = value }
    func recordCommandBindingNanoseconds(value: Int64): Unit { lastRefreshTiming.commandBindingNanoseconds = value }
    func recordSameSceneComparisonNanoseconds(value: Int64): Unit { lastRefreshTiming.sameSceneComparisonNanoseconds = value }
    func recordNativeStageAndSubmitNanoseconds(value: Int64): Unit { lastRefreshTiming.nativeStageAndSubmitNanoseconds = value }
    func recordInteractionPaintResolutionNanoseconds(value: Int64): Unit { lastRefreshTiming.interactionPaintResolutionNanoseconds = value }
    func recordInteractionPaintComparisonNanoseconds(value: Int64): Unit { lastRefreshTiming.interactionPaintComparisonNanoseconds = value }

    private func diagnosticOverlayFlags(options: CjguiComposableUiDiagnosticOverlayOptions): UInt32 {
        if (!options.enabled) { return 0u32 }
        var flags: UInt32 = 0u32
        if (options.layout) { flags += 1u32 }
        if (options.clip) { flags += 2u32 }
        if (options.effectOutput) { flags += 4u32 }
        if (options.backdropSample) { flags += 8u32 }
        return flags
    }

    func syncOverlayAfterAcceptance(sessionToken: UInt64, isWindowOpen: Bool, windowSessionIdentity: String,
        renderedScene: CjguiComposableUiScene): Unit {
        let options = diagnosticOverlayOptions
        if (!options.enabled || !isWindowOpen) { return }
        if (!options.matchesAccepted(windowSessionIdentity, renderedScene.version)) {
            let _ = setOverlay(sessionToken, isWindowOpen, windowSessionIdentity, renderedScene,
                CjguiComposableUiDiagnosticOverlayOptions(false, ownerKey: options.ownerKey))
            diagnosticOverlayStatus = "stale_snapshot"
            return
        }
        var selectedNodeId: UInt64 = 0u64
        var hasSelection: UInt8 = 0u8
        if (options.selectedIdentityKey.size > 0) {
            for (node in renderedScene.nodes()) {
                if (node.identityKey == options.selectedIdentityKey && node.nodeId >= 0) {
                    selectedNodeId = UInt64(node.nodeId)
                    hasSelection = 1u8
                    break
                }
            }
            if (hasSelection == 0u8) {
                // A removed/rebound accepted identity must not revive merely
                // because a later scene reuses the same native numeric id.
                diagnosticOverlayOptions = CjguiComposableUiDiagnosticOverlayOptions(true,
                    layout: options.layout, clip: options.clip, effectOutput: options.effectOutput,
                    backdropSample: options.backdropSample, expectedSessionIdentity: options.expectedSessionIdentity,
                    expectedAcceptedSceneVersion: options.expectedAcceptedSceneVersion, ownerKey: options.ownerKey)
            }
        }
        let status = unsafe { cjgui_internal_renderer_set_diagnostic_overlay(
            sessionToken, diagnosticOverlayFlags(diagnosticOverlayOptions), selectedNodeId, hasSelection) }
        diagnosticOverlayStatus = if (status == CJGUI_INTERNAL_RENDERER_OK) { "enabled" } else { "native_unavailable" }
    }

    func setOverlay(sessionToken: UInt64, isWindowOpen: Bool, windowSessionIdentity: String,
        renderedScene: CjguiComposableUiScene, options: CjguiComposableUiDiagnosticOverlayOptions): Bool {
        if (!isWindowOpen || renderedScene.version <= 0) { return false }
        if (options.enabled && !options.matchesAccepted(windowSessionIdentity, renderedScene.version)) { return false }
        let flags = diagnosticOverlayFlags(options)
        if (options.enabled && flags == 0u32) { return false }
        var selectedNodeId: UInt64 = 0u64
        var hasSelection: UInt8 = 0u8
        if (options.enabled && options.selectedIdentityKey.size > 0) {
            for (node in renderedScene.nodes()) {
                if (node.identityKey == options.selectedIdentityKey && node.nodeId >= 0) {
                    selectedNodeId = UInt64(node.nodeId)
                    hasSelection = 1u8
                    break
                }
            }
            if (hasSelection == 0u8) { return false }
        }
        let status = unsafe { cjgui_internal_renderer_set_diagnostic_overlay(
            sessionToken, flags, selectedNodeId, hasSelection) }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            diagnosticOverlayStatus = "native_unavailable"
            return false
        }
        diagnosticOverlayOptions = options
        diagnosticOverlayStatus = if (options.enabled) { "enabled" } else { "disabled" }
        return true
    }

    func clearOverlay(sessionToken: UInt64, isWindowOpen: Bool, windowSessionIdentity: String,
        renderedScene: CjguiComposableUiScene, ownerKey: String): Bool {
        if (ownerKey.isEmpty() || diagnosticOverlayOptions.ownerKey != ownerKey) { return false }
        return setOverlay(sessionToken, isWindowOpen, windowSessionIdentity, renderedScene,
            CjguiComposableUiDiagnosticOverlayOptions(false))
    }

    func configureWorkload(lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns, enabled: Bool): Bool {
        let configured = this.setWorkloadDiagnostics(lifetime.sessionToken, lifetime.isOpen, enabled)
        if (configured) { this.recordEnableTrace(lifetime.sessionToken, turns.ownerTraceTurnIdentity()) }
        return configured
    }

    func setWorkloadDiagnostics(sessionToken: UInt64, isWindowOpen: Bool, enabled: Bool): Bool {
        if (!isWindowOpen) {
            workloadDiagnosticsStatus = "closed"
            return false
        }
        if (!internalRendererSetEffectObservation(sessionToken, enabled)) {
            workloadDiagnosticsStatus = "native_unavailable"
            return false
        }
        workloadDiagnosticsEnabled = enabled
        workloadDiagnosticsStatus = if (enabled) { "enabled" } else { "disabled" }
        return true
    }

    func configureTiming(lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns, enabled: Bool): Bool {
        let configured = this.setTimingDiagnostics(lifetime.sessionToken, lifetime.isOpen, enabled)
        if (configured) { this.recordEnableTrace(lifetime.sessionToken, turns.ownerTraceTurnIdentity()) }
        return configured
    }

    func setTimingDiagnostics(sessionToken: UInt64, isWindowOpen: Bool, enabled: Bool): Bool {
        if (!isWindowOpen || sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            timingDiagnosticsStatus = "closed"
            return false
        }
        let nativeStatus = unsafe { cjgui_internal_renderer_set_diagnostic_timing(
            sessionToken, if (enabled) { 1u32 } else { 0u32 }) }
        if (nativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            timingDiagnosticsEnabled = false
            timingDiagnosticsStatus = "native_unavailable"
            return false
        }
        timingDiagnosticsEnabled = enabled
        timingDiagnosticsStatus = if (enabled) { "enabled" } else { "disabled" }
        return true
    }

    func recordEnableTrace(sessionToken: UInt64, turn: UInt64): Unit {
        let flags = (if (workloadDiagnosticsEnabled) { 1u64 } else { 0u64 }) +
            (if (timingDiagnosticsEnabled) { 2u64 } else { 0u64 })
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, 0u64,
            0u64, UInt64.Max, 68u32, flags)
    }

    @When[os == "macOS"]
    private func readWorkloadAttemptCounts(sessionToken: UInt64, expectedGeneration: UInt64):
        InternalRendererWorkloadAttemptCountsResult {
        var counts = CjguiInternalRendererWorkloadAttemptCounts()
        let status = unsafe { cjgui_internal_renderer_workload_attempt_counts(
            sessionToken, expectedGeneration, inout counts) }
        return InternalRendererWorkloadAttemptCountsResult(status, counts)
    }

    @When[os != "macOS"]
    private func readWorkloadAttemptCounts(sessionToken: UInt64, expectedGeneration: UInt64):
        InternalRendererWorkloadAttemptCountsResult {
        var workload = CjguiInternalRendererDiagnosticWorkload()
        let status = unsafe { cjgui_internal_renderer_diagnostic_workload(sessionToken, inout workload) }
        var counts = CjguiInternalRendererWorkloadAttemptCounts()
        counts.nodeWriteCount = workload.nodeWriteCount
        counts.nodeCloneCount = workload.nodeCloneCount
        counts.nodeAllocationCount = workload.nodeAllocationCount
        counts.textLayoutPreparationCount = workload.textLayoutPreparationCount
        counts.imageDecodeStartCount = workload.imageDecodeStartCount
        return InternalRendererWorkloadAttemptCountsResult(status, counts)
    }

    @When[os == "macOS"]
    private func readDiagnosticTextLayout(sessionToken: UInt64, nodeId: Int64, nodeIndex: UInt32,
        version: Int64): CjguiComposableUiDiagnosticTextLayout {
        var native = CjguiInternalRendererDiagnosticTextLayout()
        let result = unsafe { cjgui_internal_renderer_diagnostic_text_layout(sessionToken,
            UInt64(version), nodeIndex, UInt64(nodeId), inout native) }
        if (result == CJGUI_INTERNAL_RENDERER_OK) {
            let rect = CjguiComposableUiDiagnosticFloatRect(native.contentX, native.contentY,
                native.contentWidth, native.contentHeight)
            return CjguiComposableUiDiagnosticTextLayout("available", Int64(native.sceneVersion),
                Int64(native.frameIndex), contentRect: Some(rect), lineCount: Int64(native.lineCount),
                ellipsized: native.ellipsized != 0u32)
        }
        let reason = if (result == CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND) { "missing_node" }
            else if (result == CJGUI_INTERNAL_RENDERER_SCENE_STALE) { "not_submitted_for_version" }
            else if (result == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) { "unsupported_node" }
            else { "unavailable" }
        return CjguiComposableUiDiagnosticTextLayout(reason, version, -1)
    }

    @When[os != "macOS"]
    private func readDiagnosticTextLayout(sessionToken: UInt64, nodeId: Int64, nodeIndex: UInt32,
        version: Int64): CjguiComposableUiDiagnosticTextLayout {
        return CjguiComposableUiDiagnosticTextLayout("unsupported_backend", version, -1)
    }

    func diagnosticTextLayout(sessionToken: UInt64, isWindowOpen: Bool, windowSessionIdentity: String,
        version: Int64, submittedInputVersion: Int64, node: CjguiComposableUiDiagnosticNode,
        expectedSessionIdentity: String, expectedAcceptedSceneVersion: Int64): CjguiComposableUiDiagnosticTextLayout {
        if (!isWindowOpen) { return CjguiComposableUiDiagnosticTextLayout("closed", -1, -1) }
        if (expectedSessionIdentity != windowSessionIdentity || version <= 0 ||
            expectedAcceptedSceneVersion != version) {
            return CjguiComposableUiDiagnosticTextLayout("stale_accepted", version, -1)
        }
        if (version != submittedInputVersion) {
            return CjguiComposableUiDiagnosticTextLayout("not_submitted_for_version", version, -1)
        }
        if (node.nodeId < 0 || node.sceneIndex < 0 || node.sceneIndex > Int64(UInt32.Max)) {
            return CjguiComposableUiDiagnosticTextLayout("missing_node", version, -1)
        }
        return readDiagnosticTextLayout(sessionToken, node.nodeId, UInt32(node.sceneIndex), version)
    }

    func commandSnapshot(lifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        commandsState: CjguiWindowCommandState, maximumCommands: Int64, startIndex: Int64,
        expectedPublicationRevision: Int64): CjguiComposableUiCommandDiagnosticSnapshot {
        let isWindowOpen = lifetime.isOpen
        let session = match (lifetime.liveWindowIdentity()) {
            case Some(identity) => identity
            case None => "unavailable"
        }
        let acceptedVersion = scenes.input.version
        let publication = commandsState.publicationRevision()
        let total = Int64(commandsState.acceptedCount())
        let commands = ArrayList<CjguiComposableUiDiagnosticCommand>()
        if (!isWindowOpen) {
            return CjguiComposableUiCommandDiagnosticSnapshot("closed", session, -1, -1, 0, false,
                0, 0, commands)
        }
        let limit = if (maximumCommands <= 0) { 1 } else if (maximumCommands > 256) { 256 } else { maximumCommands }
        let first = if (startIndex < 0 || startIndex > total) { total } else { startIndex }
        var index: Int64 = first
        var status = "ok"
        if (expectedPublicationRevision >= 0 && expectedPublicationRevision != publication) {
            status = "stale_publication"
        }
        while (index < total && index < first + limit) {
            let declaration = commandsState.acceptedAt(index).declaration
            let target = commandsState.commandTargetForAcceptedScene(scenes.input, declaration)
            let reference = if (let Some(identity) <- declaration.targetReference.scopedIdentity()) {
                if (identity.isValid()) {
                    "scoped:${identity.canonicalKey()}"
                } else {
                    "scoped:invalid"
                }
            } else {
                "manual:${declaration.targetReference.manualNodeId()}"
            }
            var resolution = "resolved"
            var reason = ""
            if (!declaration.targetReference.isValid()) {
                resolution = "unavailable"
                reason = declaration.targetReference.missingIssue()
            } else if (target.nodeId < 0) {
                resolution = "unresolved"
                reason = "accepted_target_missing"
            } else if (!cjguiCommandTargetIsDeclared(target, declaration)) {
                resolution = "rejected"
                reason = "target_scope_or_action_mismatch"
            } else if (!declaration.isEnabled) {
                reason = "declaration_disabled"
            }
            commands.add(CjguiComposableUiDiagnosticCommand(declaration.id, declaration.displayName,
                declaration.focusScopeId, reference, target.nodeId, target.nodeKind, resolution,
                declaration.isEnabled, declaration.isChecked, declaration.isCheckable,
                if (declaration.hasShortcut()) { declaration.shortcut.encoded() } else { "" },
                declaration.menuGroup, declaration.menuSection, acceptedVersion, publication, reason))
            index += 1
        }
        return CjguiComposableUiCommandDiagnosticSnapshot(status, session, acceptedVersion, publication, total,
            index < total, first, index, commands)
    }

    func beginWorkloadAttempt(lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        scenes: CjguiWindowScenePublication, passMetrics: CjguiWindowPassMetrics): Unit {
        if (attemptActive()) { finalizeWorkloadAttempt(lifetime.sessionToken, "cancelled", -1, -1, turns, scenes, passMetrics) }
        let sessionToken = lifetime.sessionToken
        let isWindowOpen = lifetime.isOpen
        if (cjguiOrdinaryOwnerCostObservation.enabled) {
            refreshCostBeginNs = unsafe { cjgui_internal_renderer_owner_clock_ns() }
            refreshCostBeginTurn = turns.ownerTraceTurnIdentity()
        }
        recordEnableTrace(lifetime.sessionToken, turns.ownerTraceTurnIdentity())
        timingAttemptActive = true
        passMetrics.resetStaticLayoutFacts()
        if (!workloadDiagnosticsEnabled || !isWindowOpen ||
            sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            workloadAttemptBaseValid = false
            return
        }
        let readSpan = turns.beginOwnerTracePhase(66u32)
        let readResult = readWorkloadAttemptCounts(sessionToken, 0u64)
        let status = readResult.status
        let workload = readResult.counts
        turns.endOwnerTracePhase(66u32, readSpan)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            workloadAttemptBaseValid = false
            workloadDiagnosticsStatus = "native_unavailable"
            return
        }
        workloadAttemptBase = workload
        workloadAttemptBaseValid = true
    }

    func finalizeWorkloadAttempt(sessionToken: UInt64, result: String, acceptedScene: Int64, acceptedFrame: Int64,
        turns: CjguiWindowOwnerTurns, scenes: CjguiWindowScenePublication, passMetrics: CjguiWindowPassMetrics): Unit {
        let recordCompletedTiming = timingAttemptActive && cjguiOrdinaryOwnerCostObservation.enabled
        let totalSpan = turns.beginOwnerTracePhase(89u32)
        try {
            if (timingAttemptActive) {
                timingAttemptActive = false
                if (result == "cancelled") { lastRefreshTiming.layoutNanoseconds = -1 }
                let build = lastRefreshTiming.buildNanoseconds
                let layout = lastRefreshTiming.layoutNanoseconds
                let native = lastRefreshTiming.nativeStageAndSubmitNanoseconds
                if (build > 0) {
                    totalBuildNanoseconds = if (totalBuildNanoseconds > Int64.Max - build) {
                        Int64.Max
                    } else { totalBuildNanoseconds + build }
                }
                if (layout > 0) {
                    totalLayoutNanoseconds = if (totalLayoutNanoseconds > Int64.Max - layout) {
                        Int64.Max
                    } else { totalLayoutNanoseconds + layout }
                }
                if (native > 0) {
                    totalNativeStageAndSubmitNanoseconds = if (
                        totalNativeStageAndSubmitNanoseconds > Int64.Max - native) {
                        Int64.Max
                    } else { totalNativeStageAndSubmitNanoseconds + native }
                }
            }
            if (!workloadAttemptBaseValid) { return }
            workloadAttemptBaseValid = false
            let readSpan = turns.beginOwnerTracePhase(67u32)
            let readResult = readWorkloadAttemptCounts(sessionToken, workloadAttemptBase.sessionGeneration)
            let status = readResult.status
            let workload = readResult.counts
            turns.endOwnerTracePhase(67u32, readSpan)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                workloadDiagnosticsStatus = "native_unavailable"
                return
            }
            workloadLastResult = result
            workloadLastNodeWrites = workloadDelta(workload.nodeWriteCount, workloadAttemptBase.nodeWriteCount)
            workloadLastNodeClones = workloadDelta(workload.nodeCloneCount, workloadAttemptBase.nodeCloneCount)
            workloadLastNodeAllocations = workloadDelta(workload.nodeAllocationCount,
                workloadAttemptBase.nodeAllocationCount)
            workloadLastTextLayoutPreparations = workloadDelta(workload.textLayoutPreparationCount,
                workloadAttemptBase.textLayoutPreparationCount)
            workloadLastImageDecodeStarts = workloadDelta(workload.imageDecodeStartCount,
                workloadAttemptBase.imageDecodeStartCount)
        } finally {
            if (recordCompletedTiming && refreshCostRows <= 256) {
                refreshCostRows += 1
                if (refreshCostRows <= 256) {
                    let t = lastRefreshTiming
                    let facts = CjguiWindowDiagnosticCostFacts(turns.ownerTraceTurnIdentity(), scenes.input.version,
                        passMetrics.lastNativeMeasurementCalls(), passMetrics.lastLayoutReuseHits(),
                        passMetrics.lastLayoutReuseReplayedNodes())
                    // A retained refresh can span owner turns. Keep its real
                    // start, rather than attributing all layout/preparation
                    // to only the terminal turn printed here.
                    getStdOut().writeln("CJGUI_REFRESH_COST v=3 session=${sessionToken} turn=${facts.turn} " +
                        "begin_turn=${refreshCostBeginTurn} begin_ns=${refreshCostBeginNs} " +
                        "ordinal=${refreshCostRows} result=${result} source_scene=${facts.sourceSceneVersion} " +
                        "accepted_scene=${acceptedScene} accepted_frame=${acceptedFrame} " +
                        "mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                        "build_ns=${t.buildNanoseconds} identity_ns=${t.identityResolutionNanoseconds} " +
                        "clone_ns=${t.candidateCloneNanoseconds} participant_ns=${t.participantPreparationNanoseconds} " +
                        "layout_ns=${t.layoutNanoseconds} prepare_ns=${t.identityCandidatePrepareNanoseconds} " +
                        "commands_ns=${t.commandBindingNanoseconds} compare_ns=${t.sameSceneComparisonNanoseconds} " +
                        "native_ns=${t.nativeStageAndSubmitNanoseconds} nodes=${t.candidateNodeCount} " +
                        "measurement_calls=${facts.measurementCalls} layout_hits=${facts.layoutHits} " +
                        "layout_replayed=${facts.layoutReplayed} " +
                        "static_workers=${passMetrics.lastStaticWorkerStartCount()} " +
                        "static_rewalks=${passMetrics.lastStaticLayoutRewalkCount()} " +
                        "exact_width_hits=${passMetrics.lastStaticExactWidthHitCount()} " +
                        "yield_reason=${passMetrics.lastStaticYieldReasonValue()} " +
                        "static_builder_ns=${passMetrics.lastStaticCandidateBuilderNs()} " +
                        "layout_preparation_ns=${passMetrics.lastLayoutPreparationNs()} " +
                        "writes=${workloadLastNodeWrites} " +
                        "clones=${workloadLastNodeClones} text_preparations=${workloadLastTextLayoutPreparations}")
                } else {
                    getStdOut().writeln("CJGUI_REFRESH_COST v=1 session=${sessionToken} limit_exceeded=1 capacity=256")
                }
                getStdOut().flush()
            }
            turns.endOwnerTracePhase(89u32, totalSpan)
        }
    }

    private func workloadDelta(current: UInt64, base: UInt64): Int64 {
        if (current <= base) { return 0 }
        let delta = current - base
        return if (delta > UInt64(Int64.Max)) { Int64.Max } else { Int64(delta) }
    }

    private func workloadScalar(value: UInt64): Int64 {
        return if (value > UInt64(Int64.Max)) { Int64.Max } else { Int64(value) }
    }

    func snapshotWindow(lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        scenes: CjguiWindowScenePublication, frameObservation: CjguiWindowFrameObservation,
        displayEffects: CjguiWindowDisplayProgressState, passMetrics: CjguiWindowPassMetrics,
        inputFeedback: CjguiWindowInputFeedback, startIndex: Int64, maximumNodes: Int64, expectedSessionIdentity: String,
        expectedAcceptedSceneVersion: Int64, scalarOnly: Bool, includeNonVisible: Bool): CjguiComposableUiDiagnosticSnapshot {
        this.recordEnableTrace(lifetime.sessionToken, turns.ownerTraceTurnIdentity())
        if (lifetime.isOpen && scenes.rendered.version > 0 && !scalarOnly) {
            frameObservation.observeDisplayProgress(153u32)
        }
        let display = displayEffects.observation()
        let facts = CjguiWindowDiagnosticSceneFacts(lifetime.sessionToken, lifetime.isOpen, scenes.rendered,
            lifetime.windowIdentity,
            displayEffects.submittedSceneVersion, displayEffects.submittedFrameIndex, display.metalCompletionFrameIndex, display.metalFailureFrameIndex,
            display.metalGpuDurationMicros, passMetrics.buildPasses(), passMetrics.layoutPasses(),
            passMetrics.nativeSubmissions(), displayEffects.lastGeometry)
        return this.snapshot(facts, startIndex, maximumNodes, expectedSessionIdentity, expectedAcceptedSceneVersion,
            scalarOnly, includeNonVisible, inputFeedback)
    }

    private func snapshot(facts: CjguiWindowDiagnosticSceneFacts, startIndex: Int64, maximumNodes: Int64,
        expectedSessionIdentity: String, expectedAcceptedSceneVersion: Int64, scalarOnly: Bool,
        includeNonVisible: Bool, inputFeedback: CjguiWindowInputFeedback):
        CjguiComposableUiDiagnosticSnapshot {
        let resultNodes = ArrayList<CjguiComposableUiDiagnosticNode>()
        let active = facts.isWindowOpen && facts.renderedScene.version > 0
        let acceptedVersion = if (active) {
            facts.renderedScene.version
        } else {
            0
        }
        let session = if (active) {
            facts.windowSessionIdentity
        } else {
            "unavailable"
        }
        var state = if (active) {
            "ok"
        } else {
            "closed"
        }
        if (active && ((expectedSessionIdentity.size > 0 && expectedSessionIdentity != session) || (expectedAcceptedSceneVersion >=
            0 && expectedAcceptedSceneVersion != acceptedVersion))) {
            state = "stale_accepted"
        }
        if (startIndex < 0 || maximumNodes <= 0) {
            state = "invalid_range"
        }
        let sceneNodes = if (active && state == "ok" && !scalarOnly) {
            facts.renderedScene.nodes()
        } else {
            ArrayList<CjguiComposableUiLayoutNode>()
        }
        let hierarchy = CjguiDiagnosticHierarchyCursor(sceneNodes)
        let total = if (active && !scalarOnly) {
            facts.renderedScene.nodes().size
        } else {
            0
        }
        let begin = if (startIndex >= 0 && startIndex < total) {
            startIndex
        } else {
            total
        }
        let bound = if (maximumNodes > 256) {
            256
        } else {
            maximumNodes
        }
        var cursor = begin
        var resources = CjguiInternalRendererDiagnosticResources()
        var resourcesStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        if (active && state == "ok" && !scalarOnly) {
            resourcesStatus = unsafe { cjgui_internal_renderer_diagnostic_resources(facts.sessionToken, inout resources) }
            while (cursor < sceneNodes.size && resultNodes.size < bound) {
                let node = sceneNodes[cursor]
                hierarchy.advanceTo(cursor)
                let parentIndex = hierarchy.parentIndex
                let parentIdentity = if (parentIndex >= 0 && sceneNodes[parentIndex].identityKey.size <= 256) {
                    sceneNodes[parentIndex].identityKey
                } else { "" }
                let output = node.effectOutputBounds()
                let visible = node.bounds.intersect(node.clip).intersect(facts.renderedScene.viewport)
                let visibleOutput = output.intersect(facts.renderedScene.viewport)
                if (includeNonVisible || visible.width > 0 && visible.height > 0 || visibleOutput.width > 0 && visibleOutput.height > 0) {
                    let layoutDiagnostic = CjguiComposableUiDiagnosticLayout.fromNode(node,
                        if (parentIndex >= 0) { Some(sceneNodes[parentIndex]) } else { None },
                        facts.renderedScene.viewport, inputFeedback.interactionStateFor(node))
                    let keyAvailable = node.identityKey.size <= 256
                    let clips = ArrayList<CjguiComposableUiDiagnosticClip>()
                    let originalClips = node.clipConstraints()
                    for (clip in originalClips) {
                        if (clips.size >= 4) {
                            break
                        }
                        let ownerAvailable = clip.ownerIdentity.size <= 256
                        clips.add(
                            CjguiComposableUiDiagnosticClip(clip.rect, clip.cornerRadius, if (ownerAvailable) {
                                clip.ownerIdentity
                            } else {
                                ""
                            }, ownerAvailable))
                    }
                    var geometry = CjguiInternalRendererDiagnosticNodeGeometry()
                    let eligible = facts.submittedSceneVersion == acceptedVersion && facts.submittedFrameIndex >= 0
                    let nativeStatus = if (eligible) {
                        unsafe { cjgui_internal_renderer_diagnostic_node_geometry(facts.sessionToken, UInt32(cursor),
                            inout geometry) }
                    } else {
                        CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
                    }
                    let matching = eligible && nativeStatus == CJGUI_INTERNAL_RENDERER_OK && geometry.sceneVersion ==
                        UInt64(acceptedVersion) && geometry.frameIndex == UInt64(facts.submittedFrameIndex)
                    let geometryState = if (!eligible) {
                        "not_submitted_for_version"
                    } else if (matching) {
                        "available"
                    } else {
                        "native_unavailable"
                    }
                    let nativeOutput: ?CjguiComposableUiDiagnosticFloatRect = if (matching && geometry.flags % 2u32 ==
                        1u32) {
                        Some(
                            CjguiComposableUiDiagnosticFloatRect(geometry.outputX, geometry.outputY,
                                geometry.outputWidth, geometry.outputHeight))
                    } else {
                        None
                    }
                    let nativeSample: ?CjguiComposableUiDiagnosticFloatRect = if (matching &&
                        (geometry.flags / 2u32) % 2u32 == 1u32) {
                        Some(
                            CjguiComposableUiDiagnosticFloatRect(geometry.sampleX, geometry.sampleY,
                                geometry.sampleWidth, geometry.sampleHeight))
                    } else {
                        None
                    }
                    let cacheDisposition = if (!matching) {
                        "unavailable"
                    } else if ((geometry.flags / 2u32) % 2u32 == 0u32) {
                        "not_sampled"
                    } else if ((geometry.flags / 4u32) % 2u32 == 1u32) {
                        "redrawn"
                    } else {
                        "reused"
                    }
                    resultNodes.add(
                        CjguiComposableUiDiagnosticNode(cursor, node.nodeId, node.resourceId, node.nodeKind,
                            if (keyAvailable) {
                                node.identityKey
                            } else {
                                ""
                            }, keyAvailable, node.bounds, node.clip, clips, originalClips.size <= 4, output,
                            geometryState, if (matching) {
                                Int64(geometry.sceneVersion)
                            } else {
                                -1
                            }, if (matching) {
                                Int64(geometry.frameIndex)
                            } else {
                                -1
                            }, nativeOutput, nativeSample, cacheDisposition,
                            semanticId: if (node.semanticId.size <= 256) { node.semanticId } else { "unavailable" },
                            parentSceneIndex: parentIndex, parentIdentityKey: parentIdentity, depth: hierarchy.depth,
                            styleSummary: "font=${if (node.style.fontFamily.size <= 80) { node.style.fontFamily } else { "unavailable" }}/${node.style.fontSize}; padding=${node.style.padding}; grow=${node.style.growX}/${node.style.growY}; align=${node.style.alignX}/${node.style.alignY}; textLines=${node.style.textMaxLines}/${node.style.textOverflow}; foreground=${node.style.textColor.red}/${node.style.textColor.green}/${node.style.textColor.blue}/${node.style.textColor.alpha}",
                            fieldId: if (node.fieldId.size <= 128) { node.fieldId } else { "unavailable" },
                            actionName: if (node.operationActionName.size <= 128) { node.operationActionName } else { "unavailable" },
                            ownerTargetResourceId: node.operationResourceId, semanticIncarnation: node.semanticIncarnation,
                            layout: Some(layoutDiagnostic)))
                }
                cursor += 1
            }
        }
        let resourcesMatch = resourcesStatus == CJGUI_INTERNAL_RENDERER_OK && facts.submittedFrameIndex >= 0 &&
            resources.sceneVersion == UInt64(acceptedVersion) && resources.frameIndex == UInt64(facts.submittedFrameIndex)
        let effectObservation = if (resourcesMatch && workloadDiagnosticsEnabled) {
            internalRendererEffectObservation(facts.sessionToken, UInt64(acceptedVersion), UInt64(facts.submittedFrameIndex))
        } else { (false, Int64(-1), Int64(-1)) }
        var scalarProgress = CjguiInternalRendererComposableDisplayProgress()
        var workload = CjguiInternalRendererDiagnosticWorkload()
        var timing = CjguiInternalRendererDiagnosticTiming()
        var scalarAvailable = false
        if (active && state == "ok" && scalarOnly) {
            let published = internalRendererDiagnosticScalarSnapshot(facts.sessionToken, UInt64(acceptedVersion))
            let status = published.status
            scalarAvailable = status == CJGUI_INTERNAL_RENDERER_OK
            if (scalarAvailable) {
                scalarProgress = published.progress
                workload = published.workload
                timing = published.timing
            } else {
                state = if (status == CJGUI_INTERNAL_RENDERER_INVALID_SESSION) {
                    "stale_session"
                } else if (status == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                    "stale_accepted"
                } else {
                    "pending_native_snapshot"
                }
            }
        }
        var workloadAvailable = scalarOnly && scalarAvailable && workloadDiagnosticsEnabled
        if (active && workloadDiagnosticsEnabled && !scalarOnly) {
            let workloadStatus = unsafe { cjgui_internal_renderer_diagnostic_workload(facts.sessionToken, inout workload) }
            workloadAvailable = workloadStatus == CJGUI_INTERNAL_RENDERER_OK
            if (!workloadAvailable) {
                workloadDiagnosticsStatus = "native_unavailable"
            }
        }
        let workloadSceneVersion = if (workloadAvailable) {
            Int64(workload.sceneVersion)
        } else {
            -1
        }
        var timingAvailable = scalarOnly && scalarAvailable && timingDiagnosticsEnabled && timing.enabled == 1u32 &&
            timing.clockAvailable == 1u32 && timing.sceneVersion == UInt64(acceptedVersion)
        if (active && timingDiagnosticsEnabled && !scalarOnly) {
            let nativeTimingStatus = unsafe { cjgui_internal_renderer_diagnostic_timing(facts.sessionToken, inout timing) }
            timingAvailable = nativeTimingStatus == CJGUI_INTERNAL_RENDERER_OK && timing.enabled == 1u32 &&
                timing.clockAvailable == 1u32 && timing.sceneVersion == UInt64(acceptedVersion)
            if (!timingAvailable) {
                timingDiagnosticsStatus = "native_unavailable"
            }
        }
        let timingStatus = if (!active) {
            "closed"
        } else if (!timingDiagnosticsEnabled) {
            "disabled"
        } else if (timingAvailable) {
            "enabled"
        } else if (scalarOnly) {
            state
        } else {
            timingDiagnosticsStatus
        }
        let scalarCommitted = scalarAvailable && scalarProgress.submittedFrameIndex > 0u64 &&
            scalarProgress.submittedBackingScale > 0.0
        let scalarGeometry = if (scalarAvailable) {
            CjguiSharedOperationWindowGeometry("available", scalarProgress.currentPointWidth,
                scalarProgress.currentPointHeight, scalarProgress.currentBackingScale,
                Int64(scalarProgress.currentDrawableWidthPixels), Int64(scalarProgress.currentDrawableHeightPixels),
                Int64(scalarProgress.currentGeometryRevision), if (scalarCommitted) {
                    "committed"
                } else {
                    "none"
                }, if (scalarCommitted) {
                    scalarProgress.submittedPointWidth
                } else {
                    0.0
                }, if (scalarCommitted) {
                    scalarProgress.submittedPointHeight
                } else {
                    0.0
                }, if (scalarCommitted) {
                    scalarProgress.submittedBackingScale
                } else {
                    0.0
                }, if (scalarCommitted) {
                    Int64(scalarProgress.submittedDrawableWidthPixels)
                } else {
                    0
                }, if (scalarCommitted) {
                    Int64(scalarProgress.submittedDrawableHeightPixels)
                } else {
                    0
                }, if (scalarCommitted) {
                    Int64(scalarProgress.submittedGeometryRevision)
                } else {
                    -1
                }, if (scalarCommitted) {
                    Int64(scalarProgress.submittedSceneVersion)
                } else {
                    -1
                }, if (scalarCommitted) {
                    Int64(scalarProgress.submittedFrameIndex)
                } else {
                    -1
                })
        } else {
            CjguiSharedOperationWindowGeometry.unavailable()
        }
        return CjguiComposableUiDiagnosticSnapshot(state, session, acceptedVersion, if (scalarOnly) {
            if (scalarAvailable) {
                Int64(scalarProgress.submittedSceneVersion)
            } else {
                -1
            }
        } else {
            if (active) {
                facts.submittedSceneVersion
            } else {
                -1
            }
        }, if (scalarOnly) {
            if (scalarAvailable) {
                Int64(scalarProgress.submittedFrameIndex)
            } else {
                -1
            }
        } else {
            if (active) {
                facts.submittedFrameIndex
            } else {
                -1
            }
        }, if (scalarOnly) {
            if (scalarAvailable) {
                Int64(scalarProgress.observedMetalCompletionFrameIndex)
            } else {
                -1
            }
        } else {
            if (active) {
                facts.observedMetalCompletionFrameIndex
            } else {
                -1
            }
        }, if (scalarOnly) {
            if (scalarAvailable) {
                Int64(scalarProgress.observedMetalFailureFrameIndex)
            } else {
                -1
            }
        } else {
            if (active) {
                facts.observedMetalFailureFrameIndex
            } else {
                -1
            }
        }, if (scalarOnly) {
            if (scalarAvailable) {
                Int64(scalarProgress.observedMetalGpuDurationMicros)
            } else {
                -1
            }
        } else {
            if (active) {
                facts.observedMetalGpuDurationMicros
            } else {
                -1
            }
        }, total, begin, cursor, cursor < total, resultNodes, if (active && timingDiagnosticsEnabled) {
            lastRefreshTiming.buildNanoseconds
        } else {
            -1
        }, if (active && timingDiagnosticsEnabled) {
            lastRefreshTiming.layoutNanoseconds
        } else {
            -1
        }, if (active && timingDiagnosticsEnabled) {
            lastRefreshTiming.nativeStageAndSubmitNanoseconds
        } else {
            -1
        }, if (active) {
            facts.buildPassCount
        } else {
            0
        }, if (active) {
            facts.layoutPassCount
        } else {
            0
        }, if (active) {
            facts.nativeSubmissionCount
        } else {
            0
        }, if (resourcesMatch) {
            Int64(resources.liveEffectBytes)
        } else {
            -1
        }, if (resourcesMatch) {
            Int64(resources.cachedEffectBytes)
        } else {
            -1
        }, if (effectObservation[0]) { effectObservation[1] } else { -1 }, -1, -1,
        if (effectObservation[0]) { effectObservation[2] } else { -1 }, -1,
        diagnosticOverlayOptions.enabled, diagnosticOverlayStatus,
            Int64(diagnosticOverlayFlags(diagnosticOverlayOptions)), if (resourcesMatch) {
                Int64(resources.overlayDrawCount)
            } else {
                -1
            }, workloadEnabled: workloadDiagnosticsEnabled, workloadStatus: if (scalarOnly) {
                if (workloadAvailable) {
                    "published_scalars"
                } else {
                    state
                }
            } else {
                workloadDiagnosticsStatus
            }, workloadSceneVersion: workloadSceneVersion, nodeWriteCount: if (workloadAvailable) {
                workloadScalar(workload.nodeWriteCount)
            } else {
                -1
            }, nodeCloneCount: if (workloadAvailable) {
                workloadScalar(workload.nodeCloneCount)
            } else {
                -1
            }, nodeAllocationCount: if (workloadAvailable) {
                workloadScalar(workload.nodeAllocationCount)
            } else {
                -1
            }, textLayoutPreparationCount: if (workloadAvailable) {
                workloadScalar(workload.textLayoutPreparationCount)
            } else {
                -1
            }, imageDecodeStartCount: if (workloadAvailable) {
                workloadScalar(workload.imageDecodeStartCount)
            } else {
                -1
            }, reusableResourceBytes: if (workloadAvailable && !scalarOnly) {
                workloadScalar(workload.reusableResourceBytes)
            } else {
                -1
            }, lastAttemptWorkloadResult: if (workloadDiagnosticsEnabled) {
                workloadLastResult
            } else {
                "none"
            }, lastAttemptNodeWrites: if (workloadDiagnosticsEnabled) {
                workloadLastNodeWrites
            } else {
                -1
            }, lastAttemptNodeClones: if (workloadDiagnosticsEnabled) {
                workloadLastNodeClones
            } else {
                -1
            }, lastAttemptNodeAllocations: if (workloadDiagnosticsEnabled) {
                workloadLastNodeAllocations
            } else {
                -1
            }, lastAttemptTextLayoutPreparations: if (workloadDiagnosticsEnabled) {
                workloadLastTextLayoutPreparations
            } else {
                -1
            }, lastAttemptImageDecodeStarts: if (workloadDiagnosticsEnabled) {
                workloadLastImageDecodeStarts
            } else {
                -1
            }, geometry: if (scalarOnly) {
                scalarGeometry
            } else {
                if (active) {
                    facts.lastGeometry
                } else {
                    CjguiSharedOperationWindowGeometry.unavailable()
                }
            }, totalBuildNanoseconds: if (active && timingDiagnosticsEnabled) {
                totalBuildNanoseconds
            } else {
                -1
            }, totalLayoutNanoseconds: if (active && timingDiagnosticsEnabled) {
                totalLayoutNanoseconds
            } else {
                -1
            }, totalNativeStageAndSubmitNanoseconds: if (active && timingDiagnosticsEnabled) {
                totalNativeStageAndSubmitNanoseconds
            } else {
                -1
            }, textRasterCount: if (workloadAvailable) {
                workloadScalar(workload.textRasterCount)
            } else {
                -1
            }, textRasterBytes: if (workloadAvailable) {
                workloadScalar(workload.textRasterBytes)
            } else {
                -1
            },
                // Legacy workload micros are TESTING-only and zero in normal builds.
                // The opt-in mach_continuous_time nanosecond fields above are authoritative.
                textRasterMicros: -1, textUploadCount: if (workloadAvailable) {
                workloadScalar(workload.textUploadCount)
            } else {
                -1
            }, textUploadBytes: if (workloadAvailable) {
                workloadScalar(workload.textUploadBytes)
            } else {
                -1
            }, textUploadMicros: -1, textTextureLiveBytes: if (workloadAvailable && !scalarOnly) {
                workloadScalar(workload.textTextureLiveBytes)
            } else {
                -1
            }, textCandidatePeakBytes: if (workloadAvailable) {
                workloadScalar(workload.textCandidatePeakBytes)
            } else {
                -1
            }, timingEnabled: timingAvailable, timingStatus: timingStatus,
            timingClockSource: if (timingAvailable) {
                "mach_continuous_time"
            } else {
                "unavailable"
            }, timingSessionIdentity: if (timingAvailable) {
                session
            } else {
                "unavailable"
            }, timingAcceptedSceneVersion: if (timingAvailable) {
                Int64(timing.sceneVersion)
            } else {
                -1
            }, positionPrepareCount: if (timingAvailable) {
                workloadScalar(timing.positionPrepareCount)
            } else {
                -1
            }, positionQueryCount: if (timingAvailable) {
                workloadScalar(timing.positionQueryCount)
            } else {
                -1
            }, positionLineBuildCount: if (timingAvailable) {
                workloadScalar(timing.positionLineBuildCount)
            } else {
                -1
            }, positionCacheHitCount: if (timingAvailable) {
                workloadScalar(timing.positionCacheHitCount)
            } else {
                -1
            }, positionPrepareNanoseconds: if (timingAvailable) {
                workloadScalar(timing.positionPrepareNanoseconds)
            } else {
                -1
            }, positionQueryNanoseconds: if (timingAvailable) {
                workloadScalar(timing.positionQueryNanoseconds)
            } else {
                -1
            }, positionLineBuildNanoseconds: if (timingAvailable) {
                workloadScalar(timing.positionLineBuildNanoseconds)
            } else {
                -1
            }, encodeNanoseconds: if (timingAvailable) {
                workloadScalar(timing.encodeNanoseconds)
            } else {
                -1
            }, submitNanoseconds: if (timingAvailable) {
                workloadScalar(timing.submitNanoseconds)
            } else {
                -1
            }, textRasterNanoseconds: if (timingAvailable) {
                workloadScalar(timing.rasterNanoseconds)
            } else {
                -1
            }, textUploadNanoseconds: if (timingAvailable) {
                workloadScalar(timing.uploadNanoseconds)
            } else {
                -1
            }, timingReadCount: if (timingAvailable) {
                workloadScalar(timing.readCount)
            } else {
                -1
            }, timingReadNanoseconds: if (timingAvailable) {
                workloadScalar(timing.readNanoseconds)
            } else {
                -1
            })
    }

    func progressWorkload(sessionToken: UInt64): CjguiSharedOperationWindowWorkload {
        var nativeWorkload = CjguiInternalRendererDiagnosticWorkload()
        let workloadReadable = workloadDiagnosticsEnabled &&
            unsafe { cjgui_internal_renderer_diagnostic_workload(sessionToken, inout nativeWorkload) } ==
                CJGUI_INTERNAL_RENDERER_OK
        return if (workloadReadable) {
            CjguiSharedOperationWindowWorkload("enabled", workloadScalar(nativeWorkload.sceneVersion),
                workloadScalar(nativeWorkload.nodeWriteCount), workloadScalar(nativeWorkload.nodeCloneCount),
                workloadScalar(nativeWorkload.nodeAllocationCount),
                workloadScalar(nativeWorkload.textLayoutPreparationCount),
                workloadScalar(nativeWorkload.imageDecodeStartCount),
                workloadScalar(nativeWorkload.reusableResourceBytes), workloadLastResult,
                workloadLastNodeWrites, workloadLastNodeClones, workloadLastNodeAllocations,
                workloadLastTextLayoutPreparations, workloadLastImageDecodeStarts)
        } else if (workloadDiagnosticsEnabled) {
            CjguiSharedOperationWindowWorkload("native_unavailable", -1, -1, -1, -1, -1, -1, -1,
                "none", -1, -1, -1, -1, -1)
        } else {
            CjguiSharedOperationWindowWorkload.disabled()
        }
    }
}
