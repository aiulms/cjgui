package cjgui

/// Bounded fallback after which an unreported drawable terminal releases the
/// deferred paint. It is not a display timestamp and it never substitutes a
/// presentation fact; it only guarantees the owner resumes.
const CJGUI_WINDOW_FIRST_FRAME_PRESENTATION_FALLBACK_NS: Int64 = 50_000_000

@When[os == "macOS"]
func cjguiFirstFramePresentationTrackingSupported(): Bool { return true }

@When[os != "macOS"]
func cjguiFirstFramePresentationTrackingSupported(): Bool { return false }

/// A Ready candidate drawable is already the exact resource the retained
/// candidate needs. Service that continuation before unrelated input or
/// external work in the same already-woken owner turn.
func cjguiShouldServiceReadyCandidateBeforeInput(open: Bool, closeStops: Bool,
    hasRetainedCandidate: Bool, drawableReady: Bool): Bool {
    return open && !closeStops && hasRetainedCandidate && drawableReady
}

/// Owner-local coalescing state for interaction/animation repaint submissions.
/// It observes only the native first-frame drawable terminal. It does not own
/// or delay input delivery, domain dispatch or full projection refresh.
class CjguiWindowFirstFramePresentationGate {
    private let enabled: Bool
    private let timeoutNs: Int64
    private var observeNative = false
    private var watchedRequest: UInt64 = 0u64
    private var invalidatedRequest: UInt64 = 0u64
    private var watchedSinceNs: Int64 = 0

    init(enabled!: Bool = cjguiFirstFramePresentationTrackingSupported(),
        timeoutNs!: Int64 = CJGUI_WINDOW_FIRST_FRAME_PRESENTATION_FALLBACK_NS) {
        this.enabled = enabled
        this.timeoutNs = timeoutNs
    }

    prop isEnabled: Bool { get() { return enabled } }
    prop needsNativeObservation: Bool { get() { return enabled && observeNative } }

    /// A frame was just accepted by the owner. The next paint attempt must
    /// observe whether that exact drawable still awaits its terminal.
    func noteSubmittedFrame(): Unit {
        if (!enabled) { return }
        observeNative = true
        watchedRequest = 0u64
        invalidatedRequest = 0u64
        watchedSinceNs = 0
    }

    /// True only while the exact newest first frame still awaits a terminal.
    /// A successfully or explicitly skipped presented callback releases the
    /// next paint immediately; an unreported callback releases it after the
    /// bounded fallback so a pending repaint can never stall. Once the answer
    /// is known, later paints do not repeat the native observation.
    func shouldCoalesce(drawableRequest: UInt64, terminal: UInt32, nowNs: Int64): Bool {
        if (!enabled || !observeNative) { return false }
        if (drawableRequest == 0u64 || terminal != 0u32 ||
            drawableRequest == invalidatedRequest) {
            observeNative = false
            watchedRequest = 0u64
            return false
        }
        if (drawableRequest != watchedRequest) {
            watchedRequest = drawableRequest
            watchedSinceNs = nowNs
        }
        if (nowNs < watchedSinceNs) { watchedSinceNs = nowNs }
        if (nowNs - watchedSinceNs >= timeoutNs) {
            observeNative = false
            watchedRequest = 0u64
            return false
        }
        return true
    }

    /// This exact first frame did not become a submitted frame (missing
    /// drawable or a present error). Never coalesce on its stale native fact.
    func invalidate(drawableRequest: UInt64): Unit {
        observeNative = false
        watchedRequest = 0u64
        if (drawableRequest != 0u64) { invalidatedRequest = drawableRequest }
    }

    func reset(): Unit {
        observeNative = false
        watchedRequest = 0u64
        invalidatedRequest = 0u64
        watchedSinceNs = 0
    }
}