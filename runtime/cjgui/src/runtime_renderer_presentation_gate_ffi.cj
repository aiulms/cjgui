package cjgui

// Private drawable/presentation facts used by the window owner. They never
// create, consume or retire a lease and never change an accepted scene.

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_retained_candidate_drawable_ready(session: UInt64,
        preparationId: UInt64, projectionVersion: UInt64): UInt32
    func cjgui_internal_renderer_first_frame_presentation(session: UInt64,
        outDrawableRequest: CPointer<UInt64>, outTerminal: CPointer<UInt32>): Int32
}

@When[os == "macOS"]
func internalRendererRetainedCandidateDrawableReady(session: UInt64, preparationId: UInt64,
    projectionVersion: UInt64): Bool {
    return unsafe { cjgui_internal_renderer_retained_candidate_drawable_ready(
        session, preparationId, projectionVersion) } == 1u32
}

@When[os != "macOS"]
func internalRendererRetainedCandidateDrawableReady(session: UInt64, preparationId: UInt64,
    projectionVersion: UInt64): Bool { false }

/// The newest candidate/interaction drawable lease consumed by a submitted
/// frame and its presentation terminal: 0 awaits, 1 presented, 2 GPU failure
/// or presentation callback without a usable timestamp.
@When[os == "macOS"]
func internalRendererFirstFramePresentation(session: UInt64): (Int32, UInt64, UInt32) {
    var drawableRequest: UInt64 = 0u64
    var terminal: UInt32 = 0u32
    let status = unsafe { cjgui_internal_renderer_first_frame_presentation(
        session, inout drawableRequest, inout terminal) }
    return (status, drawableRequest, terminal)
}

@When[os != "macOS"]
func internalRendererFirstFramePresentation(session: UInt64): (Int32, UInt64, UInt32) {
    (CJGUI_INTERNAL_RENDERER_OK, 0u64, 0u32)
}