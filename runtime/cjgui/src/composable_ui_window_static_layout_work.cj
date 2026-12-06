package cjgui

import std.time.*

/// Timing and live owner-turn reads used by both synchronous and sliced layout.
class CjguiWindowLayoutSliceWork {
    private let lifetime: CjguiWindowNativeLifetime
    private let turns: CjguiWindowOwnerTurns
    private let diagnostics: CjguiWindowDiagnostics
    private let metrics: CjguiWindowPassMetrics
    private let measurerState: CjguiWindowTextMeasurerState

    init(lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns, diagnostics: CjguiWindowDiagnostics,
        metrics: CjguiWindowPassMetrics, measurerState: CjguiWindowTextMeasurerState) {
        this.lifetime = lifetime; this.turns = turns; this.diagnostics = diagnostics
        this.metrics = metrics; this.measurerState = measurerState
    }

    func admitsAdvance(): Bool { return turns.ownerBudgetAdmits(10000, "layout_advance") }

    func beginMeasurement(): (?MonoTime, UInt64) {
        let started: ?MonoTime = if (diagnostics.timingEnabled()) { Some(MonoTime.now()) } else { None }
        return (started, turns.beginOwnerTracePhase(63u32))
    }

    func endMeasurement(started: ?MonoTime, span: UInt64): Int64 {
        let elapsed: Int64 = if (let Some(begin) <- started) {
            let value = (MonoTime.now() - begin).toNanoseconds()
            if (value < 0) { 0 } else { value }
        } else { -1 }
        diagnostics.recordLayoutNanoseconds(elapsed)
        metrics.recordLayoutMeasurementSlice(if (elapsed >= 0) { elapsed / 1000000 } else { -1 },
            measurerState.current.measurementPassNativeElapsedMs(), measurerState.current.measurementPassNativeCallCount())
        turns.endOwnerTracePhase(63u32, span)
        let calls = metrics.lastNativeMeasurementCalls()
        let ms = metrics.lastNativeMeasurementMs()
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 69u32, if (calls >= 0) { UInt64(calls) } else { UInt64.Max })
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 70u32, if (ms >= 0) { UInt64(ms) } else { UInt64.Max })
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 91u32, UInt64(measurerState.current.measurementPassCacheHitCount()))
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 92u32, UInt64(measurerState.current.measurementPassCacheEvictionCount()))
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 93u32, UInt64(measurerState.current.measurementCacheEntryCount()))
        return elapsed
    }

    /// Completes one synchronous measurement using the same live measurer at both old read points.
    func measure(root: CjguiComposableUiNode, viewport: InternalRendererViewportResult,
        candidateVersion: Int64, layout: CjguiWindowLayoutPreparation,
        registry: CjguiComposableUiIdentityRegistry, scrollLayout: ?(Int64, Int64),
        startup: CjguiWindowStartupProgress): CjguiComposableUiLayoutResult {
        let (started, span) = this.beginMeasurement()
        startup.recordPhase("layout")
        measurerState.current.beginMeasurementPass()
        let result = layout.measureScene(root, viewport, candidateVersion, measurerState.current, registry, scrollLayout)
        this.endMeasurement(started, span)
        return result
    }

    func reportPrepared(elapsed: Int64, attempt: UInt64, pins: UInt64, keyBytes: UInt64): Unit {
        diagnostics.recordLayoutNanoseconds(elapsed)
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), attempt,
            0u64, UInt64.Max, 95u32, pins)
        let _ = cjguiOwnerTraceRecord(21u32, lifetime.sessionToken, turns.ownerTraceTurnIdentity(), attempt,
            0u64, UInt64.Max, 96u32, keyBytes)
    }

    /// Copy the just-finished static slice's exact-index/worker/yield facts to
    /// the pass metrics consumed by `CJGUI_REFRESH_COST`. Observation only.
    func recordStaticLayoutFacts(workerStarts: Int64, rewalks: Int64, exactWidthHits: Int64,
        yieldReason: String): Unit {
        metrics.recordStaticLayoutFacts(workerStarts, rewalks, exactWidthHits, yieldReason)
    }
}

/// Advances the static candidate only; the caller keeps the surrounding
/// exception/trace scope through the later finishProjectionLayout call.
class CjguiWindowStaticLayoutAdvance {
    private let controller: CjguiComposableUiController
    private let layout: CjguiWindowLayoutPreparation
    private let basis: CjguiWindowCandidateBasis
    private let cancellation: CjguiWindowCandidateCancellation
    private let turns: CjguiWindowOwnerTurns
    private let registry: CjguiComposableUiIdentityRegistry
    private let views: CjguiWindowViewState
    private let metrics: CjguiWindowPassMetrics
    private let diagnostics: CjguiWindowDiagnostics
    private let measurerState: CjguiWindowTextMeasurerState
    private let slice: CjguiWindowLayoutSliceWork

    init(controller: CjguiComposableUiController, layout: CjguiWindowLayoutPreparation,
        basis: CjguiWindowCandidateBasis, cancellation: CjguiWindowCandidateCancellation,
        turns: CjguiWindowOwnerTurns, registry: CjguiComposableUiIdentityRegistry, views: CjguiWindowViewState,
        metrics: CjguiWindowPassMetrics, diagnostics: CjguiWindowDiagnostics,
        measurerState: CjguiWindowTextMeasurerState, slice: CjguiWindowLayoutSliceWork) {
        this.controller = controller; this.layout = layout; this.basis = basis; this.cancellation = cancellation
        this.turns = turns; this.registry = registry; this.views = views; this.metrics = metrics
        this.diagnostics = diagnostics; this.measurerState = measurerState; this.slice = slice
    }

    func advance(candidate: CjguiComposableUiStaticLayoutPreparation,
        budget: CjguiOwnerTurnBudget): ?(CjguiComposableUiNode, CjguiComposableUiLayoutResult) {
        if (!candidate.advanceLayout(layout, budget, measurerState.current, registry, views, slice)) { return None }
        if (!turns.ownerBudgetAdmits(10000, "layout_finish")) {
            budget.needsReadyContinuation()
            return None
        }
        if (!basis.staticLayoutBasisMatches(candidate, candidate.viewport, controller.uiSceneVersion())) {
            cancellation.cancel("static_layout_finish_basis_changed")
            return None
        }
        let (root, result) = candidate.readyLayout()
        let issue = registry.replaceCandidateRoot(root)
        if (issue.size > 0) { throw CjguiLayoutPreparationFailure(issue) }
        metrics.recordLayoutPass(if (candidate.totalLayoutNanoseconds() >= 0) {
            candidate.totalLayoutNanoseconds() / 1000000
        } else { -1 }, candidate.totalNativeMeasurementMs(), candidate.totalNativeCallCount())
        diagnostics.recordLayoutNanoseconds(candidate.totalLayoutNanoseconds())
        layout.retire(candidate, Some(budget), remember: result.scene.isValid())
        return Some((root, result))
    }
}
