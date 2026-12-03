package cjgui

/// The per-session measurer is replaced at start and retirement; readers use
/// the current owner at the same point where the window previously read it.
class CjguiWindowTextMeasurerState {
    private var value = CjguiInternalRendererTextMeasurer(CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)

    prop current: CjguiInternalRendererTextMeasurer { get() { return value } }

    func resetForSession(sessionToken: UInt64): Unit {
        value = CjguiInternalRendererTextMeasurer(sessionToken)
    }
}
