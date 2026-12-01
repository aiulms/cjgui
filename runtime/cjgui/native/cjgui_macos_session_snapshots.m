#import "cjgui_macos_session_snapshots.h"
#import "cjgui_macos_owner_trace.h"
#include <pthread.h>
#include <string.h>

typedef struct CjguiWindowBackgroundSnapshotEntry {
    uint64_t sessionGeneration;
    BOOL valid;
    CjguiInternalRendererWindowBackgroundSnapshot value;
} CjguiWindowBackgroundSnapshotEntry;
static CjguiWindowBackgroundSnapshotEntry gCjguiWindowBackgroundSnapshots[kCjguiSessionCapacity];
static pthread_mutex_t gCjguiWindowBackgroundSnapshotLock = PTHREAD_MUTEX_INITIALIZER;
typedef struct CjguiViewportSnapshotEntry {
    uint64_t sessionGeneration;
    BOOL valid;
    CjguiInternalRendererViewport value;
    BOOL systemWindowValid;
    uint64_t systemWindowWords[CjguiSystemWindowSnapshotWordCount];
} CjguiViewportSnapshotEntry;
static CjguiViewportSnapshotEntry gCjguiViewportSnapshots[kCjguiSessionCapacity];
static pthread_mutex_t gCjguiViewportSnapshotLock = PTHREAD_MUTEX_INITIALIZER;
// Main publishes copied scalars; readers never inspect AppKit objects or
// borrow a session pointer. Slots are reused only under a generation check.
typedef struct CjguiDiagnosticScalarSnapshotEntry {
    uint64_t sessionGeneration;
    BOOL valid;
    CjguiDiagnosticScalarValues value;
} CjguiDiagnosticScalarSnapshotEntry;
static CjguiDiagnosticScalarSnapshotEntry gCjguiDiagnosticScalarSnapshots[kCjguiSessionCapacity];
static pthread_mutex_t gCjguiDiagnosticScalarSnapshotLock = PTHREAD_MUTEX_INITIALIZER;

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreWindowBackgroundSnapshot(NSUInteger index, uint64_t generation,
    const CjguiInternalRendererWindowBackgroundSnapshot *value) {
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    if (CjguiReadLiveSessionGeneration(index) == generation) {
        gCjguiWindowBackgroundSnapshots[index] = (CjguiWindowBackgroundSnapshotEntry){
            .sessionGeneration = generation, .valid = YES, .value = *value,
        };
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreViewportSnapshot(NSUInteger index, uint64_t generation,
    const CjguiInternalRendererViewport *value, const uint64_t *systemWindowWords) {
    CjguiViewportSnapshotEntry published = {.sessionGeneration = generation,
        .valid = YES, .value = *value, .systemWindowValid = systemWindowWords != NULL};
    if (systemWindowWords)
        memcpy(published.systemWindowWords, systemWindowWords, sizeof(published.systemWindowWords));
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    if (CjguiReadLiveSessionGeneration(index) == generation) gCjguiViewportSnapshots[index] = published;
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreDiagnosticScalarSnapshot(NSUInteger index, uint64_t generation,
    const CjguiDiagnosticScalarValues *value) {
    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    if (CjguiReadLiveSessionGeneration(index) == generation) {
        gCjguiDiagnosticScalarSnapshots[index] = (CjguiDiagnosticScalarSnapshotEntry){
            .sessionGeneration = generation, .valid = YES, .value = *value,
        };
    }
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearWindowBackgroundSnapshotForSlot(NSUInteger index,
    uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    CjguiWindowBackgroundSnapshotEntry *entry = &gCjguiWindowBackgroundSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration ||
        entry->sessionGeneration == expectedGeneration) {
        *entry = (CjguiWindowBackgroundSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiReadWindowBackgroundSnapshot(uint64_t session,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    if (!outSnapshot) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSnapshot = (CjguiInternalRendererWindowBackgroundSnapshot){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    CjguiWindowBackgroundSnapshotEntry entry = gCjguiWindowBackgroundSnapshots[index];
    if (entry.sessionGeneration != liveGeneration) {
        // The generation is read under this same lock: a stale reader cannot
        // erase a replacement session's already-published snapshot.
        gCjguiWindowBackgroundSnapshots[index] = (CjguiWindowBackgroundSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
    if (!liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != liveGeneration)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t liveAfter = CjguiReadLiveSessionGeneration(index);
    if (liveAfter != liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outSnapshot = entry.value;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiClearDiagnosticScalarSnapshot(NSUInteger index, uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    CjguiDiagnosticScalarSnapshotEntry *entry = &gCjguiDiagnosticScalarSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration || entry->sessionGeneration == expectedGeneration)
        *entry = (CjguiDiagnosticScalarSnapshotEntry){0};
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
}

static CjguiInternalRendererStatus CjguiReadDiagnosticScalarSnapshot(uint64_t session,
    uint64_t expectedGeneration, uint64_t expectedSceneVersion,
    CjguiInternalRendererComposableDisplayProgress *outProgress,
    CjguiInternalRendererDiagnosticWorkload *outWorkload,
    CjguiInternalRendererDiagnosticTiming *outTiming) {
    if (!outProgress || !outWorkload || !outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outProgress = (CjguiInternalRendererComposableDisplayProgress){0};
    *outWorkload = (CjguiInternalRendererDiagnosticWorkload){0};
    *outTiming = (CjguiInternalRendererDiagnosticTiming){0};
    if (!session || session > kCjguiSessionCapacity || !expectedGeneration)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    uint64_t live = CjguiReadLiveSessionGeneration(index);
    CjguiDiagnosticScalarSnapshotEntry entry = gCjguiDiagnosticScalarSnapshots[index];
    // Only clear a genuinely old entry, never a replacement generation.
    if (entry.sessionGeneration != live) gCjguiDiagnosticScalarSnapshots[index] = (CjguiDiagnosticScalarSnapshotEntry){0};
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
    if (!live || live != expectedGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != live) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (entry.value.workload.sceneVersion != expectedSceneVersion || entry.value.timing.sceneVersion != expectedSceneVersion)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (entry.value.workload.frameIndex != entry.value.progress.submittedFrameIndex ||
        entry.value.timing.frameIndex != entry.value.progress.submittedFrameIndex)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (CjguiReadLiveSessionGeneration(index) != live)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outProgress = entry.value.progress; *outWorkload = entry.value.workload; *outTiming = entry.value.timing;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Copies the last published progress, workload and timing.
CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_scalar_snapshot(
    uint64_t session, uint64_t expectedGeneration, uint64_t expectedSceneVersion,
    CjguiInternalRendererComposableDisplayProgress *outProgress,
    CjguiInternalRendererDiagnosticWorkload *outWorkload,
    CjguiInternalRendererDiagnosticTiming *outTiming) {
    cjgui_internal_renderer_owner_trace_boundary(session, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_BEGIN, 0, 0, 0, UINT64_MAX);
    CjguiInternalRendererStatus status = CjguiReadDiagnosticScalarSnapshot(session,
        expectedGeneration, expectedSceneVersion, outProgress, outWorkload, outTiming);
    cjgui_internal_renderer_owner_trace_boundary(session, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_END, 0, 0, 0, UINT64_MAX);
    return status;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearViewportSnapshotForSlot(NSUInteger index, uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    CjguiClearDiagnosticScalarSnapshot(index, expectedGeneration);
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    CjguiViewportSnapshotEntry *entry = &gCjguiViewportSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration ||
        entry->sessionGeneration == expectedGeneration) {
        *entry = (CjguiViewportSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiReadViewportSnapshot(uint64_t session,
    CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outViewport = (CjguiInternalRendererViewport){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    CjguiViewportSnapshotEntry entry = gCjguiViewportSnapshots[index];
    if (entry.sessionGeneration != liveGeneration) {
        // The slot and cache share this lock so an old reader cannot erase a
        // snapshot already published for a replacement renderer generation.
        gCjguiViewportSnapshots[index] = (CjguiViewportSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    if (!liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != liveGeneration)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (CjguiReadLiveSessionGeneration(index) !=
        liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outViewport = entry.value;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopySystemWindowSnapshot(NSUInteger index,
    uint64_t *words) {
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    uint64_t generation=CjguiReadLiveSessionGeneration(index);
    CjguiViewportSnapshotEntry entry=gCjguiViewportSnapshots[index];
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    if(!generation)return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if(!entry.valid || !entry.systemWindowValid || entry.sessionGeneration!=generation)
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    memcpy(words,entry.systemWindowWords,sizeof(entry.systemWindowWords));
    if(CjguiReadLiveSessionGeneration(index)!=generation) {
        memset(words,0,sizeof(entry.systemWindowWords));return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiStoredViewportHasDifferentResize(NSUInteger index,
    uint64_t generation, uint64_t resize) {
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    CjguiViewportSnapshotEntry viewport = gCjguiViewportSnapshots[index];
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    return viewport.valid && viewport.sessionGeneration == generation && viewport.value.resizeVersion != resize;
}
