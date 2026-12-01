#import "cjgui_macos_input_observations.h"
#import "cjgui_macos_interaction_queue.h"
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

static _Atomic(uint64_t) gCjguiCoordinateEpoch[kCjguiSessionCapacity];
static _Atomic(uint64_t) gCjguiMainPumpedPointerSessionGeneration[kCjguiSessionCapacity];
static _Atomic(uint64_t) gCjguiMainPumpedPointerCoordinateEpoch[kCjguiSessionCapacity];
static _Atomic(uint64_t) gCjguiOwnerConsumedPointerSessionGeneration[kCjguiSessionCapacity];
static _Atomic(uint64_t) gCjguiOwnerConsumedPointerCoordinateEpoch[kCjguiSessionCapacity];
typedef struct CjguiOwnerConsumedPointerGeometrySnapshot {
    uint64_t sessionGeneration;
    uint64_t ownerThreadId;
    CjguiInternalRendererPointerEventGeometry geometry;
} CjguiOwnerConsumedPointerGeometrySnapshot;
static CjguiOwnerConsumedPointerGeometrySnapshot gCjguiOwnerConsumedPointerGeometry[kCjguiSessionCapacity];
static pthread_mutex_t gCjguiOwnerConsumedPointerGeometryLock = PTHREAD_MUTEX_INITIALIZER;

typedef struct CjguiConsumedActivationPrefix {
    uint64_t ownerThreadId;
    CjguiInternalActivationPrefix value;
} CjguiConsumedActivationPrefix;
static CjguiConsumedActivationPrefix gCjguiConsumedActivationPrefixes[kCjguiSessionCapacity];
typedef struct CjguiPointerStreamSnapshot {
    _Atomic(uint64_t) version;
    _Atomic(uint64_t) sessionGeneration;
    _Atomic(uint64_t) bindingEpoch;
    _Atomic(uint64_t) firstSequence;
    _Atomic(uint64_t) lastSequence;
    _Atomic(uint64_t) previousSequence;
    _Atomic(uint32_t) phase;
} CjguiPointerStreamSnapshot;
static CjguiPointerStreamSnapshot gCjguiMainPumpedPointerStreams[kCjguiSessionCapacity];
static CjguiPointerStreamSnapshot gCjguiOwnerConsumedPointerStreams[kCjguiSessionCapacity];
// At most the bounded event FIFO plus its in-flight owner ticket can pin old
// accepted frames. This stores receipts only; the existing FIFO owns events.
enum { kCjguiPointerBeginOriginCapacity = 66 };
typedef struct CjguiPointerBeginOriginSlot {
    uint64_t generation;
    uint64_t latestGestureEpoch;
    uint64_t publishedSource;
    uint64_t publishedScene;
    CjguiInternalRendererPointerBeginOrigin entries[kCjguiPointerBeginOriginCapacity];
} CjguiPointerBeginOriginSlot;
static CjguiPointerBeginOriginSlot gCjguiPointerBeginOrigins[kCjguiSessionCapacity];
static pthread_mutex_t gCjguiPointerBeginOriginsLock = PTHREAD_MUTEX_INITIALIZER;
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearPointerBeginOriginsForSlot(NSUInteger index) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiPointerBeginOriginsLock);
    memset(&gCjguiPointerBeginOrigins[index], 0, sizeof(gCjguiPointerBeginOrigins[index]));
    pthread_mutex_unlock(&gCjguiPointerBeginOriginsLock);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiRetainPointerBeginOrigin(uint64_t session,
    CjguiInternalRendererPointerBeginOrigin origin) {
    if (!session || session > kCjguiSessionCapacity || !origin.sessionGeneration ||
        !origin.coordinateEpoch || !origin.gestureEpoch || !origin.sceneVersion || !origin.nodeId)
        return NO;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiPointerBeginOriginsLock);
    CjguiPointerBeginOriginSlot *slot = &gCjguiPointerBeginOrigins[index];
    uint64_t live = CjguiReadLiveSessionGeneration(index);
    if (slot->generation != live) {
        memset(slot, 0, sizeof(*slot)); slot->generation = live;
    }
    BOOL retained = NO;
    if (live == origin.sessionGeneration && origin.gestureEpoch > slot->latestGestureEpoch) {
        // AppKit can admit input after the native scene swap and before the
        // owner publishes its immutable source basis for that exact scene.
        // The preceding scene's publication cannot certify these coordinates.
        origin.sourcePublication = origin.sceneVersion == slot->publishedScene ? slot->publishedSource : 0;
        for (NSUInteger i = 0; i < kCjguiPointerBeginOriginCapacity; ++i) {
            if (slot->entries[i].gestureEpoch) continue;
            slot->entries[i] = origin;
            slot->latestGestureEpoch = origin.gestureEpoch;
            retained = YES; break;
        }
    }
    pthread_mutex_unlock(&gCjguiPointerBeginOriginsLock);
    return retained;
}
CjguiInternalRendererStatus cjgui_internal_renderer_publish_pointer_begin_source(uint64_t session,
    uint64_t generation, uint64_t publication, uint64_t sceneVersion) {
    if (!session || session > kCjguiSessionCapacity || !generation || !publication || !sceneVersion)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiPointerBeginOriginsLock);
    CjguiPointerBeginOriginSlot *slot = &gCjguiPointerBeginOrigins[index];
    uint64_t live = CjguiReadLiveSessionGeneration(index);
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (live == generation) {
        if (slot->generation != live) {
            memset(slot, 0, sizeof(*slot)); slot->generation = live;
        }
        if (publication > slot->publishedSource && sceneVersion >= slot->publishedScene) {
            slot->publishedSource = publication;
            slot->publishedScene = sceneVersion;
            for (NSUInteger i = 0; i < kCjguiPointerBeginOriginCapacity; ++i) {
                CjguiInternalRendererPointerBeginOrigin *origin = &slot->entries[i];
                if (origin->gestureEpoch && !origin->sourcePublication && origin->sceneVersion == sceneVersion)
                    origin->sourcePublication = publication;
            }
            status = CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    pthread_mutex_unlock(&gCjguiPointerBeginOriginsLock);
    return status;
}
int cjgui_internal_renderer_pointer_begin_frame_retained(uint64_t session, uint64_t publication) {
    if (!session || session > kCjguiSessionCapacity || !publication) return 0;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiPointerBeginOriginsLock);
    CjguiPointerBeginOriginSlot *slot = &gCjguiPointerBeginOrigins[index];
    uint64_t live = CjguiReadLiveSessionGeneration(index);
    BOOL retained = NO;
    if (live && slot->generation == live) {
        for (NSUInteger i = 0; i < kCjguiPointerBeginOriginCapacity; ++i) {
            if (slot->entries[i].gestureEpoch && slot->entries[i].sourcePublication == publication) {
                retained = YES; break;
            }
        }
    }
    pthread_mutex_unlock(&gCjguiPointerBeginOriginsLock);
    return retained;
}
CjguiInternalRendererStatus cjgui_internal_renderer_consume_pointer_begin_origin(uint64_t session,
    uint64_t gestureEpoch, CjguiInternalRendererPointerBeginOrigin *outOrigin) {
    if (!outOrigin) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outOrigin, 0, sizeof(*outOrigin));
    uint64_t generation = 0, binding = 0, first = 0, last = 0, previous = 0;
    uint32_t phase = 0;
    if (!gestureEpoch || !cjgui_internal_renderer_owner_consumed_pointer_fifo(session,
            &generation, &binding, &first, &last, &previous, &phase) ||
        binding != gestureEpoch || first != 1 || last != 1 || previous != 0 ||
        phase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiPointerBeginOriginsLock);
    CjguiPointerBeginOriginSlot *slot = &gCjguiPointerBeginOrigins[index];
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    uint64_t live = CjguiReadLiveSessionGeneration(index);
    if (live == generation && slot->generation == live) {
        for (NSUInteger i = 0; i < kCjguiPointerBeginOriginCapacity; ++i) {
            CjguiInternalRendererPointerBeginOrigin origin = slot->entries[i];
            if (origin.gestureEpoch != gestureEpoch) continue;
            memset(&slot->entries[i], 0, sizeof(slot->entries[i]));
            if (origin.sessionGeneration == generation && slot->latestGestureEpoch == gestureEpoch &&
                origin.sourcePublication) {
                *outOrigin = origin; status = CJGUI_INTERNAL_RENDERER_OK;
            }
            break;
        }
    }
    pthread_mutex_unlock(&gCjguiPointerBeginOriginsLock);
    return status;
}

typedef struct CjguiInputProvenanceSnapshot {
    _Atomic(uint64_t) version;
    _Atomic(uint64_t) sessionGeneration;
    _Atomic(uint64_t) sequence;
    _Atomic(uint64_t) previousSequence;
    _Atomic(uint32_t) eventKind;
} CjguiInputProvenanceSnapshot;
static CjguiInputProvenanceSnapshot gCjguiMainPumpedInputProvenance[kCjguiSessionCapacity];
static CjguiInputProvenanceSnapshot gCjguiOwnerConsumedInputProvenance[kCjguiSessionCapacity];
// A source-only, owner-issued gate closes admission before the next AppKit
// callback, without another dispatch hop. It never changes the event FIFO.

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnerConsumedPointerGeometryForSlot(NSUInteger index) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiOwnerConsumedPointerGeometryLock);
    gCjguiOwnerConsumedPointerGeometry[index] =
        (CjguiOwnerConsumedPointerGeometrySnapshot){0};
    gCjguiConsumedActivationPrefixes[index] = (CjguiConsumedActivationPrefix){0};
    pthread_mutex_unlock(&gCjguiOwnerConsumedPointerGeometryLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnerConsumedPointerGeometry(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return;
    CjguiClearOwnerConsumedPointerGeometryForSlot((NSUInteger)(session - 1));
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiCurrentNativeThreadId(void) {
    uint64_t threadId = 0;
    if (pthread_threadid_np(NULL, &threadId) != 0 || threadId == 0) return 0;
    return threadId;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishConsumedActivationPrefix(uint64_t session, uint64_t generation,
    CjguiInternalActivationPrefix prefix) {
    if (!session || session > kCjguiSessionCapacity || !generation) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t tid = CjguiCurrentNativeThreadId();
    pthread_mutex_lock(&gCjguiOwnerConsumedPointerGeometryLock);
    if (tid && CjguiReadLiveSessionGeneration(index) == generation) {
        gCjguiConsumedActivationPrefixes[index] = (CjguiConsumedActivationPrefix){tid, prefix};
    }
    pthread_mutex_unlock(&gCjguiOwnerConsumedPointerGeometryLock);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTakeOwnerConsumedActivationPrefix(
    uint64_t session, CjguiInternalActivationPrefix *outPrefix) {
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t tid = CjguiCurrentNativeThreadId();
    pthread_mutex_lock(&gCjguiOwnerConsumedPointerGeometryLock);
    uint64_t generation = CjguiReadLiveSessionGeneration(index);
    CjguiConsumedActivationPrefix snapshot = gCjguiConsumedActivationPrefixes[index];
    BOOL exact = tid && tid == snapshot.ownerThreadId && generation &&
        (!snapshot.value.nonce || snapshot.value.sessionGeneration == generation);
    if (exact) gCjguiConsumedActivationPrefixes[index] = (CjguiConsumedActivationPrefix){0};
    pthread_mutex_unlock(&gCjguiOwnerConsumedPointerGeometryLock);
    if (!exact || CjguiReadLiveSessionGeneration(index) != generation)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    *outPrefix = snapshot.value;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishOwnerConsumedPointerGeometry(uint64_t session,
    uint64_t sessionGeneration, uint64_t ownerThreadId,
    CjguiInternalRendererPointerEventGeometry geometry) {
    if (!session || session > kCjguiSessionCapacity || !sessionGeneration || !ownerThreadId) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t liveBefore = CjguiReadLiveSessionGeneration(index);
    if (liveBefore != sessionGeneration) return;
    pthread_mutex_lock(&gCjguiOwnerConsumedPointerGeometryLock);
    uint64_t liveAfter = CjguiReadLiveSessionGeneration(index);
    if (liveAfter == sessionGeneration) {
        gCjguiOwnerConsumedPointerGeometry[index] =
            (CjguiOwnerConsumedPointerGeometrySnapshot){
                .sessionGeneration = sessionGeneration,
                .ownerThreadId = ownerThreadId,
                .geometry = geometry,
            };
    }
    pthread_mutex_unlock(&gCjguiOwnerConsumedPointerGeometryLock);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiReadOwnerConsumedPointerGeometry(uint64_t session,
    CjguiInternalRendererPointerEventGeometry *outGeometry) {
    if (!outGeometry || !session || session > kCjguiSessionCapacity) return NO;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t ownerThreadId = CjguiCurrentNativeThreadId();
    if (!ownerThreadId) return NO;
    pthread_mutex_lock(&gCjguiOwnerConsumedPointerGeometryLock);
    // Read generation while holding the same lock that protects the snapshot.
    // A getter delayed before this lock must not use an old generation value
    // to erase geometry already published for a replacement owner.
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    CjguiOwnerConsumedPointerGeometrySnapshot snapshot =
        gCjguiOwnerConsumedPointerGeometry[index];
    // One bounded read belongs to the thread that consumed the ticket. A
    // different thread cannot steal it; stale generations are cleared, and
    // the matching owner clears its entry before returning the copy.
    if (snapshot.sessionGeneration != liveGeneration ||
        snapshot.ownerThreadId == ownerThreadId) {
        gCjguiOwnerConsumedPointerGeometry[index] =
            (CjguiOwnerConsumedPointerGeometrySnapshot){0};
    }
    pthread_mutex_unlock(&gCjguiOwnerConsumedPointerGeometryLock);
    uint64_t liveAfter = CjguiReadLiveSessionGeneration(index);
    if (!liveGeneration || liveGeneration != liveAfter || snapshot.sessionGeneration != liveGeneration ||
        snapshot.ownerThreadId != ownerThreadId) return NO;
    *outGeometry = snapshot.geometry;
    return YES;
}

uint64_t cjgui_internal_renderer_coordinate_lifetime(uint64_t session,uint64_t *outSessionGeneration) {
    if(outSessionGeneration) *outSessionGeneration=0;
    if(!session || session>kCjguiSessionCapacity) return 0;
    NSUInteger index=(NSUInteger)(session-1);
    uint64_t generationBefore=CjguiReadLiveSessionGeneration(index);
    uint64_t epoch=atomic_load_explicit(&gCjguiCoordinateEpoch[index],memory_order_acquire);
    uint64_t generationAfter=CjguiReadLiveSessionGeneration(index);
    if(!generationBefore || generationBefore!=generationAfter || !epoch) return 0;
    if(outSessionGeneration) *outSessionGeneration=generationBefore;
    return epoch;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPointerStreamPhase(uint32_t phase) {
    return phase >= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN &&
        phase <= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL;
}

static BOOL CjguiPointerStreamTupleValid(uint64_t sessionGeneration, uint64_t bindingEpoch,
    uint64_t firstSequence, uint64_t lastSequence, uint64_t previousSequence, uint32_t phase) {
    if (!sessionGeneration || !bindingEpoch || !firstSequence || !lastSequence ||
        lastSequence < firstSequence || !CjguiPointerStreamPhase(phase)) return NO;
    if (phase == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN)
        return firstSequence == 1 && lastSequence == 1 && previousSequence == 0;
    if (previousSequence == UINT64_MAX || previousSequence + 1 != firstSequence) return NO;
    if (phase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE)
        return lastSequence == firstSequence;
    return YES;
}

static void CjguiStorePointerStreamSnapshot(CjguiPointerStreamSnapshot *snapshot,
    uint64_t sessionGeneration, uint64_t bindingEpoch, uint64_t firstSequence,
    uint64_t lastSequence, uint64_t previousSequence, uint32_t phase) {
    if (!snapshot) return;
    uint64_t version = atomic_load_explicit(&snapshot->version, memory_order_acquire);
    BOOL locked = NO;
    for (NSUInteger attempt = 0; attempt < 64; ++attempt) {
        if (version & 1) {
            version = atomic_load_explicit(&snapshot->version, memory_order_acquire);
            continue;
        }
        uint64_t writing = version + 1;
        if (atomic_compare_exchange_weak_explicit(&snapshot->version, &version, writing,
                memory_order_acq_rel, memory_order_acquire)) {
            locked = YES;
            break;
        }
    }
    if (!locked) return;
    BOOL valid = CjguiPointerStreamTupleValid(sessionGeneration, bindingEpoch,
        firstSequence, lastSequence, previousSequence, phase);
    atomic_store_explicit(&snapshot->sessionGeneration, valid ? sessionGeneration : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->bindingEpoch, valid ? bindingEpoch : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->firstSequence, valid ? firstSequence : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->lastSequence, valid ? lastSequence : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->previousSequence, valid ? previousSequence : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->phase, valid ? phase : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->version, version + 2, memory_order_release);
}

static int CjguiReadPointerStreamSnapshot(uint64_t session, CjguiPointerStreamSnapshot *slots,
    uint64_t *outSessionGeneration, uint64_t *outBindingEpoch, uint64_t *outFirstSequence,
    uint64_t *outLastSequence, uint64_t *outPreviousSequence, uint32_t *outPhase) {
    if (outSessionGeneration) *outSessionGeneration = 0;
    if (outBindingEpoch) *outBindingEpoch = 0;
    if (outFirstSequence) *outFirstSequence = 0;
    if (outLastSequence) *outLastSequence = 0;
    if (outPreviousSequence) *outPreviousSequence = 0;
    if (outPhase) *outPhase = 0;
    if (!session || session > kCjguiSessionCapacity) return 0;
    NSUInteger index = (NSUInteger)(session - 1);
    CjguiPointerStreamSnapshot *snapshot = &slots[index];
    for (NSUInteger attempt = 0; attempt < 8; ++attempt) {
        uint64_t before = atomic_load_explicit(&snapshot->version, memory_order_acquire);
        if (before & 1) continue;
        uint64_t generation = atomic_load_explicit(&snapshot->sessionGeneration, memory_order_relaxed);
        uint64_t binding = atomic_load_explicit(&snapshot->bindingEpoch, memory_order_relaxed);
        uint64_t first = atomic_load_explicit(&snapshot->firstSequence, memory_order_relaxed);
        uint64_t last = atomic_load_explicit(&snapshot->lastSequence, memory_order_relaxed);
        uint64_t previous = atomic_load_explicit(&snapshot->previousSequence, memory_order_relaxed);
        uint32_t phase = atomic_load_explicit(&snapshot->phase, memory_order_relaxed);
        uint64_t after = atomic_load_explicit(&snapshot->version, memory_order_acquire);
        uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
        if (before != after || (after & 1) || !CjguiPointerStreamTupleValid(
                generation, binding, first, last, previous, phase) || generation != liveGeneration)
            return 0;
        if (outSessionGeneration) *outSessionGeneration = generation;
        if (outBindingEpoch) *outBindingEpoch = binding;
        if (outFirstSequence) *outFirstSequence = first;
        if (outLastSequence) *outLastSequence = last;
        if (outPreviousSequence) *outPreviousSequence = previous;
        if (outPhase) *outPhase = phase;
        return 1;
    }
    return 0;
}

static void CjguiStoreInputProvenance(CjguiInputProvenanceSnapshot *snapshot,
    uint64_t generation, uint64_t sequence, uint64_t previousSequence, uint32_t eventKind);

int cjgui_internal_renderer_main_pumped_pointer_fifo(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outBindingEpoch,
    uint64_t *outFirstSequence, uint64_t *outLastSequence,
    uint64_t *outPreviousSequence, uint32_t *outPhase) {
    return CjguiReadPointerStreamSnapshot(session, gCjguiMainPumpedPointerStreams,
        outSessionGeneration, outBindingEpoch, outFirstSequence, outLastSequence,
        outPreviousSequence, outPhase);
}

int cjgui_internal_renderer_owner_consumed_pointer_fifo(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outBindingEpoch,
    uint64_t *outFirstSequence, uint64_t *outLastSequence,
    uint64_t *outPreviousSequence, uint32_t *outPhase) {
    return CjguiReadPointerStreamSnapshot(session, gCjguiOwnerConsumedPointerStreams,
        outSessionGeneration, outBindingEpoch, outFirstSequence, outLastSequence,
        outPreviousSequence, outPhase);
}

void cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(uint64_t session,
    uint64_t sessionGeneration, uint64_t bindingEpoch, uint64_t firstSequence,
    uint64_t lastSequence, uint64_t previousSequence, uint32_t phase) {
    if (!session || session > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    if (sessionGeneration != liveGeneration || !CjguiPointerStreamTupleValid(
            sessionGeneration, bindingEpoch, firstSequence, lastSequence, previousSequence, phase)) {
        CjguiStorePointerStreamSnapshot(&gCjguiOwnerConsumedPointerStreams[index], 0, 0, 0, 0, 0, 0);
        return;
    }
    CjguiStorePointerStreamSnapshot(&gCjguiOwnerConsumedPointerStreams[index], sessionGeneration,
        bindingEpoch, firstSequence, lastSequence, previousSequence, phase);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedPointerStream(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return;
    CjguiStorePointerStreamSnapshot(
        &gCjguiMainPumpedPointerStreams[session - 1], 0, 0, 0, 0, 0, 0);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearPointerStreamSnapshotsForSlot(NSUInteger index) {
    if (index >= kCjguiSessionCapacity) return;
    CjguiStorePointerStreamSnapshot(&gCjguiMainPumpedPointerStreams[index], 0, 0, 0, 0, 0, 0);
    CjguiStorePointerStreamSnapshot(&gCjguiOwnerConsumedPointerStreams[index], 0, 0, 0, 0, 0, 0);
    CjguiStoreInputProvenance(&gCjguiMainPumpedInputProvenance[index], 0, 0, 0, 0);
    CjguiStoreInputProvenance(&gCjguiOwnerConsumedInputProvenance[index], 0, 0, 0, 0);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedPointerStream(uint64_t session, uint64_t generation, CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction ||
        session > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    BOOL valid = interaction.kind == interaction.pointerStreamPhase &&
        interaction.pointerStreamSessionGeneration == generation &&
        interaction.pointerStreamBindingEpoch == interaction.bindingEpoch &&
        liveGeneration == generation && CjguiPointerStreamTupleValid(
            interaction.pointerStreamSessionGeneration, interaction.pointerStreamBindingEpoch,
            interaction.pointerStreamFirstSequence, interaction.pointerStreamLastSequence,
            interaction.pointerStreamPreviousSequence, interaction.pointerStreamPhase);
    CjguiStorePointerStreamSnapshot(&gCjguiMainPumpedPointerStreams[index],
        valid ? interaction.pointerStreamSessionGeneration : 0,
        valid ? interaction.pointerStreamBindingEpoch : 0,
        valid ? interaction.pointerStreamFirstSequence : 0,
        valid ? interaction.pointerStreamLastSequence : 0,
        valid ? interaction.pointerStreamPreviousSequence : 0,
        valid ? interaction.pointerStreamPhase : 0);
}

static BOOL CjguiInputProvenanceTupleValid(uint64_t generation, uint64_t sequence,
    uint64_t previousSequence, uint32_t eventKind) {
    return generation != 0 && sequence != 0 &&
        (eventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
         eventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND) &&
        previousSequence != UINT64_MAX && previousSequence + 1 == sequence;
}

static void CjguiStoreInputProvenance(CjguiInputProvenanceSnapshot *snapshot,
    uint64_t generation, uint64_t sequence, uint64_t previousSequence, uint32_t eventKind) {
    if (!snapshot) return;
    uint64_t version = atomic_load_explicit(&snapshot->version, memory_order_acquire);
    BOOL locked = NO;
    for (NSUInteger attempt = 0; attempt < 64; ++attempt) {
        if (version & 1) {
            version = atomic_load_explicit(&snapshot->version, memory_order_acquire);
            continue;
        }
        if (atomic_compare_exchange_weak_explicit(&snapshot->version, &version, version + 1,
                memory_order_acq_rel, memory_order_acquire)) {
            locked = YES;
            break;
        }
    }
    if (!locked) return;
    BOOL valid = CjguiInputProvenanceTupleValid(generation, sequence, previousSequence, eventKind);
    atomic_store_explicit(&snapshot->sessionGeneration, valid ? generation : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->sequence, valid ? sequence : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->previousSequence, valid ? previousSequence : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->eventKind, valid ? eventKind : 0, memory_order_relaxed);
    atomic_store_explicit(&snapshot->version, version + 2, memory_order_release);
}

static int CjguiReadInputProvenance(uint64_t session, CjguiInputProvenanceSnapshot *slots,
    uint64_t *outGeneration, uint64_t *outSequence, uint64_t *outPreviousSequence,
    uint32_t *outEventKind) {
    if (outGeneration) *outGeneration = 0;
    if (outSequence) *outSequence = 0;
    if (outPreviousSequence) *outPreviousSequence = 0;
    if (outEventKind) *outEventKind = 0;
    if (!session || session > kCjguiSessionCapacity) return 0;
    NSUInteger index = (NSUInteger)(session - 1);
    CjguiInputProvenanceSnapshot *snapshot = &slots[index];
    for (NSUInteger attempt = 0; attempt < 8; ++attempt) {
        uint64_t before = atomic_load_explicit(&snapshot->version, memory_order_acquire);
        if (before & 1) continue;
        uint64_t generation = atomic_load_explicit(&snapshot->sessionGeneration, memory_order_relaxed);
        uint64_t sequence = atomic_load_explicit(&snapshot->sequence, memory_order_relaxed);
        uint64_t previous = atomic_load_explicit(&snapshot->previousSequence, memory_order_relaxed);
        uint32_t kind = atomic_load_explicit(&snapshot->eventKind, memory_order_relaxed);
        uint64_t after = atomic_load_explicit(&snapshot->version, memory_order_acquire);
        uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
        if (before != after || (after & 1) || generation != liveGeneration ||
            !CjguiInputProvenanceTupleValid(generation, sequence, previous, kind)) return 0;
        if (outGeneration) *outGeneration = generation;
        if (outSequence) *outSequence = sequence;
        if (outPreviousSequence) *outPreviousSequence = previous;
        if (outEventKind) *outEventKind = kind;
        return 1;
    }
    return 0;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedInputProvenance(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(session - 1);
    CjguiStoreInputProvenance(&gCjguiMainPumpedInputProvenance[index], 0, 0, 0, 0);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedInputProvenance(uint64_t session, uint64_t generation, CJGuiInternalQueuedInteraction *interaction, BOOL commandBranchValid) {
    if (!session || !interaction ||
        session > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    BOOL valid = (interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
        (interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
         commandBranchValid)) &&
        interaction.inputSessionGeneration == generation &&
        liveGeneration == generation && CjguiInputProvenanceTupleValid(
            interaction.inputSessionGeneration, interaction.inputSequence,
            interaction.inputPreviousSequence, interaction.kind);
    CjguiStoreInputProvenance(&gCjguiMainPumpedInputProvenance[index],
        valid ? interaction.inputSessionGeneration : 0, valid ? interaction.inputSequence : 0,
        valid ? interaction.inputPreviousSequence : 0, valid ? interaction.kind : 0);
}

int cjgui_internal_renderer_main_pumped_input_provenance(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outSequence,
    uint64_t *outPreviousSequence, uint32_t *outEventKind) {
    return CjguiReadInputProvenance(session, gCjguiMainPumpedInputProvenance,
        outSessionGeneration, outSequence, outPreviousSequence, outEventKind);
}

int cjgui_internal_renderer_owner_consumed_input_provenance(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outSequence,
    uint64_t *outPreviousSequence, uint32_t *outEventKind) {
    return CjguiReadInputProvenance(session, gCjguiOwnerConsumedInputProvenance,
        outSessionGeneration, outSequence, outPreviousSequence, outEventKind);
}

void cjgui_internal_renderer_publish_owner_consumed_input_provenance(uint64_t session,
    uint64_t sessionGeneration, uint64_t sequence, uint64_t previousSequence,
    uint32_t eventKind) {
    if (!session || session > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t liveGeneration = CjguiReadLiveSessionGeneration(index);
    BOOL valid = liveGeneration == sessionGeneration && CjguiInputProvenanceTupleValid(
        sessionGeneration, sequence, previousSequence, eventKind);
    CjguiStoreInputProvenance(&gCjguiOwnerConsumedInputProvenance[index],
        valid ? sessionGeneration : 0, valid ? sequence : 0,
        valid ? previousSequence : 0, valid ? eventKind : 0);
}

static void CjguiStorePointerCoordinateTuple(_Atomic(uint64_t) *generationSlot,
                                             _Atomic(uint64_t) *epochSlot,
                                             uint64_t sessionGeneration,
                                             uint64_t coordinateEpoch) {
    atomic_store_explicit(epochSlot,0,memory_order_release);
    atomic_store_explicit(generationSlot,0,memory_order_release);
    if(!sessionGeneration || !coordinateEpoch) return;
    atomic_store_explicit(generationSlot,sessionGeneration,memory_order_relaxed);
    atomic_store_explicit(epochSlot,coordinateEpoch,memory_order_release);
}

static int CjguiReadPointerCoordinateTuple(uint64_t session,
                                          _Atomic(uint64_t) *generationSlots,
                                          _Atomic(uint64_t) *epochSlots,
                                          uint64_t *outSessionGeneration,
                                          uint64_t *outCoordinateEpoch) {
    if(outSessionGeneration) *outSessionGeneration=0;
    if(outCoordinateEpoch) *outCoordinateEpoch=0;
    if(!session || session>kCjguiSessionCapacity) return 0;
    NSUInteger index=(NSUInteger)(session-1);
    uint64_t epochBefore=atomic_load_explicit(&epochSlots[index],memory_order_acquire);
    uint64_t generation=atomic_load_explicit(&generationSlots[index],memory_order_acquire);
    uint64_t epochAfter=atomic_load_explicit(&epochSlots[index],memory_order_acquire);
    uint64_t liveGeneration=CjguiReadLiveSessionGeneration(index);
    if(!epochBefore || epochBefore!=epochAfter || !generation || generation!=liveGeneration) return 0;
    if(outSessionGeneration) *outSessionGeneration=generation;
    if(outCoordinateEpoch) *outCoordinateEpoch=epochBefore;
    return 1;
}

int cjgui_internal_renderer_main_pumped_pointer_coordinate_lifetime(
    uint64_t session,uint64_t *outSessionGeneration,uint64_t *outCoordinateEpoch) {
    return CjguiReadPointerCoordinateTuple(session,gCjguiMainPumpedPointerSessionGeneration,
        gCjguiMainPumpedPointerCoordinateEpoch,outSessionGeneration,outCoordinateEpoch);
}

int cjgui_internal_renderer_owner_consumed_pointer_coordinate_lifetime(
    uint64_t session,uint64_t *outSessionGeneration,uint64_t *outCoordinateEpoch) {
    return CjguiReadPointerCoordinateTuple(session,gCjguiOwnerConsumedPointerSessionGeneration,
        gCjguiOwnerConsumedPointerCoordinateEpoch,outSessionGeneration,outCoordinateEpoch);
}

void cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(
    uint64_t session,uint64_t sessionGeneration,uint64_t coordinateEpoch) {
    if(!session || session>kCjguiSessionCapacity) return;
    NSUInteger index=(NSUInteger)(session-1);
    uint64_t liveGeneration=CjguiReadLiveSessionGeneration(index);
    if(!sessionGeneration || sessionGeneration!=liveGeneration || !coordinateEpoch) {
        CjguiStorePointerCoordinateTuple(&gCjguiOwnerConsumedPointerSessionGeneration[index],
            &gCjguiOwnerConsumedPointerCoordinateEpoch[index],0,0);
        return;
    }
    CjguiStorePointerCoordinateTuple(&gCjguiOwnerConsumedPointerSessionGeneration[index],
        &gCjguiOwnerConsumedPointerCoordinateEpoch[index],sessionGeneration,coordinateEpoch);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedPointerCoordinateLifetime(uint64_t session, uint64_t sessionGeneration) {
    if(!session || session>kCjguiSessionCapacity) return;
    NSUInteger index=(NSUInteger)(session-1);
    if(CjguiReadLiveSessionGeneration(index)!=sessionGeneration)
        return;
    CjguiStorePointerCoordinateTuple(&gCjguiMainPumpedPointerSessionGeneration[index],
        &gCjguiMainPumpedPointerCoordinateEpoch[index],0,0);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedPointerCoordinateLifetime(uint64_t session, uint64_t sessionGeneration, CJGuiInternalQueuedInteraction *interaction) {
    if(!session || session>kCjguiSessionCapacity) return;
    NSUInteger index=(NSUInteger)(session-1);
    uint64_t generation=interaction.coordinateSessionGeneration;
    uint64_t epoch=interaction.coordinateEpoch;
    uint64_t liveGeneration=CjguiReadLiveSessionGeneration(index);
    if(!generation || generation!=sessionGeneration || generation!=liveGeneration || !epoch) {
        CjguiStorePointerCoordinateTuple(&gCjguiMainPumpedPointerSessionGeneration[index],
            &gCjguiMainPumpedPointerCoordinateEpoch[index],0,0);
        return;
    }
    CjguiStorePointerCoordinateTuple(&gCjguiMainPumpedPointerSessionGeneration[index],
        &gCjguiMainPumpedPointerCoordinateEpoch[index],generation,epoch);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAdvanceCoordinateLifetimeEpoch(uint64_t sessionToken,
    uint64_t sessionGeneration, uint64_t *outNext) {
    if (!sessionToken || sessionToken > kCjguiSessionCapacity || !sessionGeneration) return NO;
    NSUInteger index = (NSUInteger)(sessionToken - 1);
    if (CjguiReadLiveSessionGeneration(index) != sessionGeneration) return NO;
    uint64_t current = atomic_load_explicit(&gCjguiCoordinateEpoch[index], memory_order_acquire);
    while (current) {
        uint64_t next = current == UINT64_MAX ? 0 : current + 1;
        if (atomic_compare_exchange_weak_explicit(&gCjguiCoordinateEpoch[index], &current, next,
                memory_order_acq_rel, memory_order_acquire)) {
            *outNext = next;
            return YES;
        }
    }
    return NO;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiInvalidateCoordinateLifetimeEpoch(uint64_t sessionToken,
    uint64_t sessionGeneration) {
    if (!sessionToken || sessionToken > kCjguiSessionCapacity || !sessionGeneration) return NO;
    NSUInteger index = (NSUInteger)(sessionToken - 1);
    if (CjguiReadLiveSessionGeneration(index) != sessionGeneration) return NO;
    atomic_store_explicit(&gCjguiCoordinateEpoch[index], 0, memory_order_release);
    return YES;
}


CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetCoordinateLifetimeForSlot(NSUInteger index) {
    atomic_store_explicit(&gCjguiCoordinateEpoch[index], 0, memory_order_relaxed);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishCoordinateLifetimeForSlot(NSUInteger index) {
    atomic_store_explicit(&gCjguiCoordinateEpoch[index], 1, memory_order_release);
}
