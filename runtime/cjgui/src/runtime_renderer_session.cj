package cjgui


// runtime_renderer_session.cj
//
// INTERNAL / UNSTABLE Cangjie wrapper for the runtime-owned internal renderer
// sidecar (runtime/cjgui/native/cjgui_internal_renderer.*).
//
// This file only carries real data and behavior:
//   - @C struct mappings (layout-identical to the C POD structs);
//   - foreign func declarations for the internal C ABI;
//   - session token handling;
//   - create/present/pump/close/destroy calls with centralized unsafe
//     encapsulation.
//
// It does NOT introduce public Cangjie API. All symbols use default internal
// visibility. It does NOT write runtime_state or renderer_state.
//
// CFFI rules honored:
//   - foreign calls happen inside unsafe {};
//   - inout pointers are only valid for the duration of the call and the C
//     side never stores them;
//   - no Objective-C / Metal pointer crosses the boundary, only UInt64
//     session tokens and POD structs.
//
// Note on result records: Cangjie forbids @C struct members in tuples, so
// multi-value returns use plain internal scalar records below. These hold the
// real frame/event scalars, not Bool/readiness/plan/receipt wrappers.

// ---- internal status codes (mirror CjguiInternalRendererStatus) ----

func internalRendererRequestApplicationStop(): Unit {
    unsafe { cjgui_internal_renderer_request_application_stop() }
}

func internalRendererCompleteApplicationExitRequest(): Unit {
    unsafe { cjgui_internal_renderer_complete_application_exit_request() }
}

func internalRendererRetainApplicationExitLifecycleOwner(): Unit {
    unsafe { cjgui_internal_renderer_retain_application_exit_lifecycle_owner() }
}

func internalRendererReleaseApplicationExitLifecycleOwner(): Unit {
    unsafe { cjgui_internal_renderer_release_application_exit_lifecycle_owner() }
}

func internalRendererHasUnkeyedApplicationExitRequest(): Bool {
    return unsafe { cjgui_internal_renderer_has_unkeyed_application_exit_request() } != 0u8
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_take_unkeyed_application_exit_request(): UInt8
}

@When[os == "macOS"]
func internalRendererTakeUnkeyedApplicationExitRequest(): Bool {
    return unsafe { cjgui_internal_renderer_take_unkeyed_application_exit_request() } != 0u8
}

@When[os != "macOS"]
func internalRendererTakeUnkeyedApplicationExitRequest(): Bool {
    return internalRendererHasUnkeyedApplicationExitRequest()
}

func internalRendererCreate(config: CjguiInternalRendererConfig): InternalRendererCreateResult {
    var cfg = config
    var status: Int32 = 0
    var token: UInt64 = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
    unsafe {
        token = cjgui_internal_renderer_create(inout cfg, inout status)
    }
    return InternalRendererCreateResult(token, status)
}

func internalRendererSetWindowTitle(session: UInt64, title: String): Int32 {
    let cTitle = unsafe { LibC.mallocCString(title) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (titleResource = cTitle.asResource()) {
        unsafe { status = cjgui_internal_renderer_set_window_title(session, titleResource.value) }
    }
    return status
}

func internalRendererRequestClose(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    cjguiOwnerTraceBoundary(session, 0u64, 167u32, 0u32, 166u32, 0u64, UInt64.Max)
    unsafe {
        status = cjgui_internal_renderer_request_close(session)
    }
    cjguiOwnerTraceBoundary(session, 0u64, 168u32, 0u32, 166u32,
        if (status >= 0) { UInt64(status) } else { UInt64.Max }, UInt64.Max)
    return status
}

// macOS destroy already closes the actual NSWindow synchronously before it
// releases the session. A separate pre-close adds an unnecessary main hop.
// Other backends keep their original pre-close protocol.
@When[os == "macOS"]
func internalRendererRequestCloseBeforeDestroy(session: UInt64): Unit {}

@When[os != "macOS"]
func internalRendererRequestCloseBeforeDestroy(session: UInt64): Unit {
    let _ = internalRendererRequestClose(session)
}

@When[os == "macOS"]
func internalRendererCloseStopsNewOwnerWork(closePending: Bool, retryPending: Bool): Bool {
    return closePending || retryPending
}

@When[os != "macOS"]
func internalRendererCloseStopsNewOwnerWork(closePending: Bool, retryPending: Bool): Bool { return false }

func internalRendererDestroy(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    cjguiOwnerTraceBoundary(session, 0u64, 164u32, 0u32, 163u32, 0u64, UInt64.Max)
    unsafe {
        status = cjgui_internal_renderer_destroy(session)
    }
    cjguiOwnerTraceBoundary(session, 0u64, 165u32, 0u32, 163u32,
        if (status >= 0) { UInt64(status) } else { UInt64.Max }, UInt64.Max)
    return status
}

@When[os == "macOS"]
func internalRendererExitPreflight(session: UInt64): (Int32, UInt64) {
    var generation = 0u64
    let status = unsafe { cjgui_internal_renderer_exit_preflight(session, inout generation) }
    return (status, generation)
}

@When[os == "macOS"]
func internalRendererExitCommit(sessions: Array<UInt64>, generations: Array<UInt64>): Int32 {
    if (sessions.size == 0 || sessions.size != generations.size || sessions.size > 4) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    }
    return unsafe {
        let a = acquireArrayRawData(sessions)
        let b = acquireArrayRawData(generations)
        let status = cjgui_internal_renderer_exit_commit(a.pointer, b.pointer, UInt32(sessions.size))
        releaseArrayRawData(b)
        releaseArrayRawData(a)
        status
    }
}

@When[os != "macOS"]
func internalRendererExitPreflight(session: UInt64): (Int32, UInt64) {
    return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0u64)
}

@When[os != "macOS"]
func internalRendererExitCommit(sessions: Array<UInt64>, generations: Array<UInt64>): Int32 {
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
}

@When[os == "macOS"]
func internalRendererAtomicExitCommitSupported(): Bool { return true }

@When[os != "macOS"]
func internalRendererAtomicExitCommitSupported(): Bool { return false }

func internalRendererOccupiedSessionCount(): UInt32 {
    var count: UInt32 = 0
    unsafe {
        count = cjgui_internal_renderer_occupied_session_count()
    }
    return count
}

// ---- experimental bounded document preview API ----
