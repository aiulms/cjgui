#import "cjgui_macos_owner_trace.h"
#import "cjgui_internal_renderer.h"

#import <AppKit/NSEvent.h>
#include <dlfcn.h>

#import <mach/mach.h>
#import <mach/thread_info.h>
#import <mach/mach_vm.h>
#if defined(__arm64__)
#import <mach/arm/thread_status.h>
#elif defined(__x86_64__)
#import <mach/i386/thread_status.h>
#endif
#include <errno.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

// Owns the bounded trace rings, wait notifications and sampler threads.
// Accepts scalar events about the renderer and queries only coordinate lifetime.

enum { CJGUI_OWNER_TRACE_CAPACITY = 32768, CJGUI_OWNER_TRACE_SLOW_CAPACITY = 8192, CJGUI_OWNER_TRACE_INTERACTION_CAPACITY = 8192,
       CJGUI_OWNER_TRACE_CRITICAL_CAPACITY = 8192, CJGUI_OWNER_TRACE_STARTUP_CAPACITY = 4096,
       CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY = 8192 };
enum { CJGUI_OWNER_TRACE_SAMPLE_CAPACITY = 4096, CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES = 2,
       CJGUI_OWNER_TRACE_WATCH_CAPACITY = 16 };
typedef struct CjguiOwnerTraceRecord {
    _Atomic(uint64_t) publishedSequence;
    _Atomic(bool) writing;
    uint64_t sequence;
    uint64_t monoNs;
    uint64_t cpuNs;
    uint64_t session;
    uint64_t turn;
    uint64_t request;
    uint64_t dispatch;
    uint64_t generation;
    uint64_t span;
    uint64_t threadId;
    uint64_t managedThreadId;
    uint64_t ownerConsumeTurn;
    uint64_t ownerConsumeGeneration;
    uint64_t ownerConsumeThreadId;
    uint32_t kind;
    uint32_t phase;
    uint8_t cpuValid;
} CjguiOwnerTraceRecord;
typedef struct CjguiOwnerTraceStackSample {
    _Atomic(uint64_t) publishedSequence;
    _Atomic(bool) writing;
    uint64_t sequence;
    uint64_t pid;
    uint64_t startedNs;
    uint64_t finishedNs;
    uint64_t suspendNs;
    uint64_t infoStartedNs;
    uint64_t infoFinishedNs;
    uint64_t registerPauseStartedNs;
    uint64_t registerPauseFinishedNs;
    uint64_t registerStateStartedNs;
    uint64_t registerStateFinishedNs;
    uint64_t session;
    uint64_t turn;
    uint64_t request;
    uint64_t dispatch;
    uint64_t generation;
    uint64_t span;
    uint64_t threadId;
    uint64_t expectedThreadId;
    uint64_t observedThreadId;
    uint64_t watchLease;
    uint64_t retiredNs;
    uint64_t cpuNs;
    uint64_t pc;
    uint64_t fp;
    uint64_t sp;
    uint64_t frames[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES];
    uint32_t phase;
    int32_t runState;
    int32_t infoStatus;
    int32_t suspendStatus;
    int32_t stateStatus;
    int32_t resumeStatus;
    int32_t frameStatus;
    uint8_t role;
    uint8_t cpuValid;
    uint8_t pauseValid;
    uint8_t infoIntervalValid;
    uint8_t registerPauseIntervalValid;
    uint8_t registerStateIntervalValid;
    uint8_t frameCount;
    uint8_t frameModel;
} CjguiOwnerTraceStackSample;
enum { CjguiTraceWatchFree, CjguiTraceWatchLive, CjguiTraceWatchSampling,
    CjguiTraceWatchRetired, CjguiTraceWatchReleasing, CjguiTraceWatchQuarantined };
enum { CjguiTraceSamplerUnstarted, CjguiTraceSamplerRunning,
    CjguiTraceSamplerStopping, CjguiTraceSamplerStopped };
typedef struct CjguiOwnerTraceWatch {
    BOOL active;
    BOOL sampling;
    BOOL releaseClaimed;
    uint8_t state;
    uint64_t leaseEpoch;
    uint64_t retiredNs;
    uint8_t kind;
    uint64_t key;
    uint64_t session;
    uint64_t turn;
    uint64_t request;
    uint64_t dispatch;
    uint64_t generation;
    uint32_t phase;
    thread_t ownerThread;
    uint64_t ownerThreadId;
} CjguiOwnerTraceWatch;
static CjguiOwnerTraceRecord gCjguiOwnerTraceRecords[CJGUI_OWNER_TRACE_CAPACITY];
// Preserve bounded input/selection evidence and the complete prefix of the
// first owner turn when ordinary idle records advance the main ring.
static CjguiOwnerTraceRecord gCjguiOwnerTraceCriticalRecords[CJGUI_OWNER_TRACE_CRITICAL_CAPACITY];
static CjguiOwnerTraceRecord gCjguiOwnerTraceStartupRecords[CJGUI_OWNER_TRACE_STARTUP_CAPACITY];
static CjguiOwnerTraceRecord gCjguiOwnerTraceActivityRecords[CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY];
// Preserve the largest complete slow turn with bounded context after the main
// ring advances. A larger complete turn replaces it; its exact sequence
// bounds and copy losses are included in the export footer.
static CjguiOwnerTraceRecord gCjguiOwnerTraceSlowRecords[CJGUI_OWNER_TRACE_SLOW_CAPACITY];
// Partition the original activity allocation:8192 rolling +8192 slow-input records.
static CjguiOwnerTraceRecord gCjguiOwnerTraceInteractionRecords[CJGUI_OWNER_TRACE_INTERACTION_CAPACITY];
static _Atomic(bool) gCjguiOwnerTraceActiveHasDirectInput = false;
static _Atomic(bool) gCjguiOwnerTracePointerGestureActive[4];
static _Atomic(uint64_t) gCjguiOwnerTracePointerGestureGeneration[4];
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionNext = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionTurn = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionSession = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionWorkNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionFirst = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionLast = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceInteractionSourceMissing = 0;
// Explicit one-input diagnostic mode shares the existing interaction storage.
// State 1 collects, 2 has an exact request, 3 awaits its owner return, 4 is sealed.
static _Atomic(uint32_t) gCjguiOwnerTraceTargetState = 0;
static pthread_mutex_t gCjguiOwnerTraceTargetLock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gCjguiOwnerTraceTargetSession, gCjguiOwnerTraceTargetGeneration;
static uint64_t gCjguiOwnerTraceTargetRaw, gCjguiOwnerTraceTargetRawNs;
static uint64_t gCjguiOwnerTraceTargetFirst, gCjguiOwnerTraceTargetFirstAfterRaw;
static uint64_t gCjguiOwnerTraceTargetBeginSequence, gCjguiOwnerTraceTargetScanMissing;
static BOOL gCjguiOwnerTraceTargetRawPrefixUnknown;
static uint64_t gCjguiOwnerTraceTargetRequest, gCjguiOwnerTraceTargetAcceptedTurn;
static uint64_t gCjguiOwnerTraceTargetScene, gCjguiOwnerTraceTargetFrame;
static _Atomic(uint64_t) gCjguiOwnerTraceLongestInteractionTurn = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceLongestInteractionSession = 0;
static uint64_t gCjguiOwnerTraceSelectorSession, gCjguiOwnerTraceSelectorGeneration;
static uint64_t gCjguiOwnerTraceSelectorRaw, gCjguiOwnerTraceSelectorUserdata;
static uint64_t gCjguiOwnerTraceSelectorSourcePid;
static uint64_t gCjguiOwnerTraceSelectorSelectedRaw, gCjguiOwnerTraceSelectorSelectedReceipt;

static uint64_t CjguiOwnerTracePositiveEnvironment(const char *name) {
    const char *p = getenv(name); uint64_t value = 0;
    if (!p || !*p) return 0;
    for (; *p; p++) {
        if (*p < '0' || *p > '9' || value > (UINT64_MAX - (uint64_t)(*p - '0')) / 10) return 0;
        value = value * 10 + (uint64_t)(*p - '0');
    }
    return value;
}
static void CjguiOwnerTraceConfigureTargetSelector(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!CjguiOwnerPhaseTraceEnabled() || !getenv("CJGUI_INPUT_LINK_TRACE")) return;
        gCjguiOwnerTraceSelectorSession = CjguiOwnerTracePositiveEnvironment("CJGUI_OWNER_TRACE_TARGET_SESSION");
        gCjguiOwnerTraceSelectorGeneration = CjguiOwnerTracePositiveEnvironment("CJGUI_OWNER_TRACE_TARGET_GENERATION");
        gCjguiOwnerTraceSelectorRaw = CjguiOwnerTracePositiveEnvironment("CJGUI_OWNER_TRACE_TARGET_RAW");
        const char *rawText = getenv("CJGUI_OWNER_TRACE_TARGET_RAW");
        if (!gCjguiOwnerTraceSelectorRaw && (!rawText || strcmp(rawText, "0") == 0)) {
            gCjguiOwnerTraceSelectorUserdata = CjguiOwnerTracePositiveEnvironment("CJGUI_OWNER_TRACE_TARGET_EVENT_USERDATA");
            gCjguiOwnerTraceSelectorSourcePid = CjguiOwnerTracePositiveEnvironment("CJGUI_OWNER_TRACE_TARGET_EVENT_SOURCE_PID");
            if (gCjguiOwnerTraceSelectorUserdata > INT64_MAX) gCjguiOwnerTraceSelectorUserdata = 0;
            if (gCjguiOwnerTraceSelectorSourcePid > INT32_MAX) gCjguiOwnerTraceSelectorSourcePid = 0;
            if (gCjguiOwnerTraceSelectorUserdata && gCjguiOwnerTraceSelectorSourcePid) {
                gCjguiOwnerTraceSelectorUserdata = 0;
                gCjguiOwnerTraceSelectorSourcePid = 0;
            }
        }
    });
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceObserveTargetRaw(uint64_t session, uint64_t generation,
    uint64_t raw, uint64_t receipt, uint64_t eventType, BOOL cgAvailable, uint64_t userdata, int64_t sourcePid) {
    CjguiOwnerTraceConfigureTargetSelector();
    if ((!gCjguiOwnerTraceSelectorUserdata && !gCjguiOwnerTraceSelectorSourcePid) ||
        !cgAvailable || eventType != NSEventTypeScrollWheel ||
        !raw || !receipt || session != gCjguiOwnerTraceSelectorSession ||
        generation != gCjguiOwnerTraceSelectorGeneration ||
        (gCjguiOwnerTraceSelectorUserdata && userdata != gCjguiOwnerTraceSelectorUserdata) ||
        (gCjguiOwnerTraceSelectorSourcePid && sourcePid != (int64_t)gCjguiOwnerTraceSelectorSourcePid)) return;
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    if (!gCjguiOwnerTraceSelectorSelectedRaw) {
        gCjguiOwnerTraceSelectorSelectedRaw = raw;
        gCjguiOwnerTraceSelectorSelectedReceipt = receipt;
    }
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
}
uint64_t cjgui_internal_renderer_owner_trace_target_selected_raw(uint64_t session, uint64_t generation) {
    CjguiOwnerTraceConfigureTargetSelector();
    if ((!gCjguiOwnerTraceSelectorUserdata && !gCjguiOwnerTraceSelectorSourcePid) || session != gCjguiOwnerTraceSelectorSession ||
        generation != gCjguiOwnerTraceSelectorGeneration) return 0;
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    uint64_t raw = gCjguiOwnerTraceSelectorSelectedRaw;
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
    return raw;
}
static CjguiOwnerTraceStackSample gCjguiOwnerTraceStackSamples[CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
// A second fixed-size ring keeps samples for the selected completed slow turn
// after the ordinary most-recent sample ring advances.
static CjguiOwnerTraceStackSample gCjguiOwnerTraceSlowStackSamples[CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
static CjguiOwnerTraceWatch gCjguiOwnerTraceWatches[CJGUI_OWNER_TRACE_WATCH_CAPACITY];
static pthread_mutex_t gCjguiOwnerTraceWatchLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCjguiOwnerTraceWatchCondition = PTHREAD_COND_INITIALIZER;
static pthread_t gCjguiOwnerTraceSamplerThread;
static BOOL gCjguiOwnerTraceSamplerStarted = NO;
static BOOL gCjguiOwnerTraceSamplerStop = NO;
static uint8_t gCjguiOwnerTraceSamplerState = CjguiTraceSamplerUnstarted;
static BOOL gCjguiOwnerTraceSamplerJoinOwner = NO;
static uint64_t gCjguiOwnerTraceWatchNextLease = 1;
static _Atomic(uint64_t) gCjguiOwnerTraceSamplerSelectedLease = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSamplerInFlight = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSamplerStoppedObserved = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceResumeUnresolved = 0;
#ifdef CJGUI_INTERNAL_RENDERER_TESTING
static void (*gCjguiOwnerTraceBorrowHook)(int, uint64_t);
static void (*gCjguiOwnerTraceCompleteHook)(int, uint64_t);
#endif
static thread_t gCjguiOwnerTraceMainThread = MACH_PORT_NULL;
static _Atomic(uint64_t) gCjguiOwnerTraceSampleSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSampleDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSamplePauseNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSamplePauseUnknown = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSampleOverwritten = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowSampleFirst = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowSampleLast = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowSampleCount = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowSampleDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceWatchDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceNextSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCriticalNext = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCriticalFirstSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCriticalLastSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCriticalOverwritten = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCriticalDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupCount = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupFirstSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupLastSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupSession = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceStartupTurn = UINT64_MAX;
static _Atomic(uint8_t) gCjguiOwnerTraceStartupState = 0; // 0 unseen, 1 capturing first outer turn, 2 complete
static _Atomic(uint64_t) gCjguiOwnerTraceActivityNext = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityFirstSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityLastSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityOverwritten = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityDropped = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityCaptureCount = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivityCopyNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActivitySourceMissing = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActiveStartSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActiveSession = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceActiveTurn = UINT64_MAX;
static _Atomic(bool) gCjguiOwnerTraceActiveHasCriticalObservation = false;
static _Atomic(uint64_t) gCjguiOwnerTraceFirstNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceDispatchSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceCurrentTurn = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceTurnStartNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceTurnStartIdentity = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceTurnStartSession = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceTurnStartGeneration = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceTurnStartThread = UINT64_MAX;
static _Atomic(bool) gCjguiOwnerTraceTurnHasOuterBegin = false;
static _Atomic(uint64_t) gCjguiOwnerTraceCurrentTurnIdleNs = 0;
// The common allowance may wait without entering the legacy native pump.
// Reuse its original credited fact for retention, never add it a second time.
static _Atomic(bool) gCjguiOwnerTraceSharedIdleObserved;
static _Atomic(bool) gCjguiOwnerTraceSharedIdleKnown;
static _Atomic(uint64_t) gCjguiOwnerTraceSharedIdleNs;

static _Atomic(uint64_t) gCjguiOwnerWaitTraceNextId = 0;
static _Atomic(uint64_t) gCjguiOwnerWaitTraceActiveId = 0;
static _Atomic(uint64_t) gCjguiOwnerWaitTraceActiveSession = 0;
static _Atomic(uint64_t) gCjguiOwnerWaitTraceActiveTurn = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerWaitTraceActiveGeneration = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowTurn = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowWorkNs = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowFirstSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowLastSequence = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowDropped = 0;
static _Atomic(uint32_t) gCjguiOwnerTraceSlowPostRemaining = 0;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowCaptureStartedNs = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowCaptureFinishedNs = UINT64_MAX;
static _Atomic(uint64_t) gCjguiOwnerTraceSlowCaptureCostNs = UINT64_MAX;
static _Atomic(bool) gCjguiOwnerTraceExitHandlerRegistrationAttempted = false;
static _Atomic(bool) gCjguiOwnerTraceExitHandlerRegistered = false;
static _Atomic(bool) gCjguiOwnerTraceEnabledObserved = false;
static _Atomic(bool) gCjguiOwnerTraceExportStarted = false;
static _Atomic(uint8_t) gCjguiOwnerTraceExportState = 0; // 0 new, 1 writing, 2 done, 3 failed
static _Atomic(bool) gCjguiOwnerTraceFinalExport = false;
static pthread_mutex_t gCjguiOwnerTraceExportLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCjguiOwnerTraceExportCondition = PTHREAD_COND_INITIALIZER;
static pthread_t gCjguiOwnerTraceExportThread;
static uint64_t CjguiOwnerTraceThreadCpu(uint64_t *outThreadId, BOOL *outValid);
static void CjguiOwnerTraceCaptureSlowStackSamples(uint64_t turn);
static uint64_t CjguiOwnerTraceAppendManaged(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t managedThreadId);

static BOOL CjguiOwnerTraceIsRetentionCritical(uint32_t kind, uint32_t phase) {
    if (kind == CJGUI_OWNER_TRACE_OBSERVATION_SCALAR && phase >=465 && phase<=467) return YES;
    if (phase >= 320 && phase <= 356) return YES;
    if (kind == CJGUI_OWNER_TRACE_OBSERVATION_SCALAR && phase >= CJGUI_OWNER_PHASE_SELECTION_INSTALLED &&
        phase <= CJGUI_OWNER_PHASE_SELECTION_DRAW_OWNER_TURN) return YES;
    switch (phase) {
        case CJGUI_OWNER_PHASE_ACCEPTED_FOCUS_SELECTION:
        case CJGUI_OWNER_PHASE_NATIVE_INPUT_PUBLICATION:
        case CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION:
        case CJGUI_OWNER_PHASE_NATIVE_READ_SELECTION:
        case CJGUI_OWNER_PHASE_NATIVE_RECOVER_TEXT_PROXY:
        case CJGUI_OWNER_PHASE_NATIVE_FORM_EVENT_TEXT:
        case CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION:
            return YES;
        default:
            return NO;
    }
}

static BOOL CjguiOwnerTraceIsFixedPreparationSummary(uint32_t kind, uint32_t phase) {
    return kind == CJGUI_OWNER_TRACE_OBSERVATION_SCALAR && phase >=
        CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_COPIED && phase <=
        CJGUI_OWNER_PHASE_PREPARATION_GEOMETRY_WRITTEN;
}

static BOOL CjguiOwnerTraceIsFixedWaitSummary(uint32_t kind, uint32_t phase) {
    return kind == CJGUI_OWNER_TRACE_OBSERVATION_SCALAR && phase >=
        CJGUI_OWNER_PHASE_OWNER_WAIT_ABSOLUTE_DEADLINE && phase <=
        CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_REFRESH_DEMAND_REVISION;
}

static BOOL CjguiOwnerTraceCopyToRetention(CjguiOwnerTraceRecord *source, uint64_t sourceSequence,
    CjguiOwnerTraceRecord *records, uint32_t capacity, _Atomic(uint64_t) *next,
    BOOL fixedPrefix, _Atomic(uint64_t) *dropped, _Atomic(uint64_t) *overwritten) {
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&source->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) {
        atomic_fetch_add_explicit(dropped, 1, memory_order_relaxed);
        return NO;
    }
    if (atomic_load_explicit(&source->publishedSequence, memory_order_acquire) != sourceSequence) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        atomic_fetch_add_explicit(dropped, 1, memory_order_relaxed);
        return NO;
    }
    uint64_t ordinal = atomic_fetch_add_explicit(next, 1, memory_order_relaxed);
    if (fixedPrefix && ordinal >= capacity) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        atomic_fetch_add_explicit(dropped, 1, memory_order_relaxed);
        return NO;
    }
    if (!fixedPrefix && ordinal >= capacity && overwritten)
        atomic_fetch_add_explicit(overwritten, 1, memory_order_relaxed);
    CjguiOwnerTraceRecord *destination = &records[ordinal % capacity];
    expected = false;
    if (!atomic_compare_exchange_strong_explicit(&destination->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        atomic_fetch_add_explicit(dropped, 1, memory_order_relaxed);
        return NO;
    }
    destination->sequence = source->sequence;
    destination->monoNs = source->monoNs;
    destination->cpuNs = source->cpuNs;
    destination->session = source->session;
    destination->turn = source->turn;
    destination->request = source->request;
    destination->dispatch = source->dispatch;
    destination->generation = source->generation;
    destination->span = source->span;
    destination->threadId = source->threadId;
    destination->managedThreadId = source->managedThreadId;
    destination->ownerConsumeTurn = source->ownerConsumeTurn;
    destination->ownerConsumeGeneration = source->ownerConsumeGeneration;
    destination->ownerConsumeThreadId = source->ownerConsumeThreadId;
    destination->kind = source->kind;
    destination->phase = source->phase;
    destination->cpuValid = source->cpuValid;
    atomic_store_explicit(&destination->publishedSequence, ordinal + 1, memory_order_release);
    atomic_store_explicit(&destination->writing, false, memory_order_release);
    atomic_store_explicit(&source->writing, false, memory_order_release);
    return YES;
}

static void CjguiOwnerTraceCaptureActivityTurn(uint64_t session, uint64_t turn, uint64_t endSequence) {
    if (!atomic_load_explicit(&gCjguiOwnerTraceActiveHasCriticalObservation, memory_order_acquire) ||
        session != atomic_load_explicit(&gCjguiOwnerTraceActiveSession, memory_order_relaxed) ||
        turn != atomic_load_explicit(&gCjguiOwnerTraceActiveTurn, memory_order_relaxed)) return;
    uint64_t startedNs = CjguiOwnerTraceNanoseconds();
    uint64_t firstSequence = atomic_load_explicit(&gCjguiOwnerTraceActiveStartSequence, memory_order_relaxed);
    uint64_t earliest = endSequence > CJGUI_OWNER_TRACE_CAPACITY ?
        endSequence - CJGUI_OWNER_TRACE_CAPACITY + 1 : 1;
    if (firstSequence < earliest) {
        atomic_fetch_add_explicit(&gCjguiOwnerTraceActivitySourceMissing, earliest - firstSequence,
            memory_order_relaxed);
        firstSequence = earliest;
    }
    for (uint64_t sourceSequence = firstSequence; sourceSequence <= endSequence; sourceSequence++) {
        CjguiOwnerTraceRecord *source = &gCjguiOwnerTraceRecords[
            (sourceSequence - 1) % CJGUI_OWNER_TRACE_CAPACITY];
        bool expected = false;
        if (!atomic_compare_exchange_strong_explicit(&source->writing, &expected, true,
                memory_order_acquire, memory_order_relaxed)) {
            atomic_fetch_add_explicit(&gCjguiOwnerTraceActivitySourceMissing, 1, memory_order_relaxed);
            continue;
        }
        // This is a retained interval, not a session projection. One real
        // owner turn may pump sibling native windows, and its measured idle
        // endpoints belong to those sessions. Keep the original records and
        // actor identities; consumers attribute physical overlap and credit
        // idle only on the actual owner OS thread. Filtering by the outer
        // session loses those endpoints after the source ring wraps.
        BOOL belongs = atomic_load_explicit(&source->publishedSequence, memory_order_acquire) == sourceSequence;
        atomic_store_explicit(&source->writing, false, memory_order_release);
        if (!belongs) continue;
        uint64_t ordinal = atomic_load_explicit(&gCjguiOwnerTraceActivityNext, memory_order_relaxed);
        if (CjguiOwnerTraceCopyToRetention(source, sourceSequence, gCjguiOwnerTraceActivityRecords,
                CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY, &gCjguiOwnerTraceActivityNext, NO,
                &gCjguiOwnerTraceActivityDropped, &gCjguiOwnerTraceActivityOverwritten)) {
            uint64_t retainedFirst = sourceSequence;
            if (ordinal >= CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY)
                retainedFirst = gCjguiOwnerTraceActivityRecords[(ordinal + 1) %
                    CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY].sequence;
            uint64_t unset = 0;
            if (ordinal < CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY)
                atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceActivityFirstSequence, &unset,
                    retainedFirst, memory_order_relaxed, memory_order_relaxed);
            else
                atomic_store_explicit(&gCjguiOwnerTraceActivityFirstSequence, retainedFirst, memory_order_relaxed);
            atomic_store_explicit(&gCjguiOwnerTraceActivityLastSequence, sourceSequence, memory_order_relaxed);
        }
    }
    atomic_fetch_add_explicit(&gCjguiOwnerTraceActivityCaptureCount, 1, memory_order_relaxed);
    uint64_t finishedNs = CjguiOwnerTraceNanoseconds();
    if (finishedNs >= startedNs)
        atomic_fetch_add_explicit(&gCjguiOwnerTraceActivityCopyNs, finishedNs - startedNs,
            memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceActiveHasCriticalObservation, false, memory_order_release);
}


// Opt-in compact complete owner-round costs. The verbose trace may overwrite;
// this table never does. Saturated storage keeps total/slow/max counters but
// forbids an exact distribution or complete gate claim.
#define CJGUI_OWNER_TURN_COST_CAPACITY 65536u
#define CJGUI_OWNER_TURN_COST_CREDIT_PHASE 400u
static const uint64_t CjguiOwnerTurnCostLimitNs = UINT64_C(16000000);
typedef struct {
    uint64_t turn, session, beginNs, endNs, idleNs, beginTid, endTid;
    bool idleKnown;
} CjguiOwnerTurnCostRow;
static CjguiOwnerTurnCostRow gCjguiOwnerTurnCosts[CJGUI_OWNER_TURN_COST_CAPACITY];
static CjguiOwnerTurnCostRow gCjguiOwnerTurnCostOpen;
static bool gCjguiOwnerTurnCostIsOpen;
static pthread_mutex_t gCjguiOwnerTurnCostLock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gCjguiOwnerTurnCostBegins, gCjguiOwnerTurnCostEnds, gCjguiOwnerTurnCostComplete;
static uint64_t gCjguiOwnerTurnCostUnpaired, gCjguiOwnerTurnCostAbandoned, gCjguiOwnerTurnCostLost;
static uint64_t gCjguiOwnerTurnCostUnknownIdle, gCjguiOwnerTurnCostOver16, gCjguiOwnerTurnCostMaxWork;
static uint64_t gCjguiOwnerTurnCostWallSum, gCjguiOwnerTurnCostIdleSum, gCjguiOwnerTurnCostWorkSum;
static uint64_t gCjguiOwnerTurnCostRows;
static bool gCjguiOwnerTurnCostExported;
static bool gCjguiOwnerTurnCostExportSucceeded;
static void CjguiOwnerTurnCostExport(void);
static bool CjguiOwnerTurnCostEnabled(void) {
    static _Atomic(int) state=-1;
    int value=atomic_load_explicit(&state,memory_order_acquire);
    if (value<0) {
        const char *env=getenv("CJGUI_OWNER_TURN_COST");
        int next=env && strcmp(env,"1")==0;
        int unset=-1;
        if (atomic_compare_exchange_strong_explicit(&state,&unset,next,memory_order_acq_rel,memory_order_relaxed)) {
            if (next && atexit(CjguiOwnerTurnCostExport)!=0) atomic_store(&state,0);
        }
        value=atomic_load_explicit(&state,memory_order_acquire);
    }
    return value==1;
}
static void CjguiOwnerTurnCostObserve(uint32_t stage,uint64_t session,uint64_t turn,
    uint64_t now,uint64_t tid,uint64_t value) {
    if (stage!=CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN && stage!=CJGUI_OWNER_PHASE_OWNER_OUTER_END &&
        stage!=CJGUI_OWNER_TURN_COST_CREDIT_PHASE) return;
    pthread_mutex_lock(&gCjguiOwnerTurnCostLock);
    if (stage==CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN) {
        gCjguiOwnerTurnCostBegins++;
        if (gCjguiOwnerTurnCostIsOpen) gCjguiOwnerTurnCostAbandoned++;
        gCjguiOwnerTurnCostOpen=(CjguiOwnerTurnCostRow){.turn=turn,.session=session,.beginNs=now,.beginTid=tid};
        gCjguiOwnerTurnCostIsOpen=true;
    } else if (stage==CJGUI_OWNER_TURN_COST_CREDIT_PHASE) {
        if (!gCjguiOwnerTurnCostIsOpen || gCjguiOwnerTurnCostOpen.turn!=turn) {
            gCjguiOwnerTurnCostUnpaired++;
        } else if (gCjguiOwnerTurnCostOpen.idleKnown && gCjguiOwnerTurnCostOpen.idleNs!=value) {
            // Never replace an earlier credited fact with a contradictory total.
            gCjguiOwnerTurnCostOpen.idleKnown=false;
            gCjguiOwnerTurnCostUnpaired++;
        } else {
            gCjguiOwnerTurnCostOpen.idleNs=value;
            gCjguiOwnerTurnCostOpen.idleKnown=true;
        }
        // No accounting change: project only the already accepted common
        // credit into the matching trace interval. Session0 is the allowance's
        // existing transport identity; its outer session/start/OS-thread must
        // still match exactly. Contradictory/foreign credit cannot become work.
        CjguiOwnerTurnCostRow original=gCjguiOwnerTurnCostOpen;
        BOOL sameOuter=gCjguiOwnerTurnCostIsOpen && original.turn==turn &&
            atomic_load(&gCjguiOwnerTraceTurnHasOuterBegin) &&
            atomic_load(&gCjguiOwnerTraceTurnStartIdentity)==turn &&
            atomic_load(&gCjguiOwnerTraceTurnStartSession)==original.session &&
            atomic_load(&gCjguiOwnerTraceTurnStartNs)==original.beginNs;
        if (sameOuter) {
            BOOL known=original.idleKnown && (session==0 || session==original.session) &&
                tid==original.beginTid && tid==atomic_load(&gCjguiOwnerTraceTurnStartThread) &&
                now>=original.beginNs && original.idleNs<=now-original.beginNs;
            atomic_store(&gCjguiOwnerTraceSharedIdleNs,original.idleNs);
            atomic_store(&gCjguiOwnerTraceSharedIdleKnown,known);
            atomic_store_explicit(&gCjguiOwnerTraceSharedIdleObserved,true,memory_order_release);
        }
    } else {
        gCjguiOwnerTurnCostEnds++;
        if (!gCjguiOwnerTurnCostIsOpen || gCjguiOwnerTurnCostOpen.turn!=turn ||
            !turn || turn==UINT64_MAX || now<gCjguiOwnerTurnCostOpen.beginNs) {
            gCjguiOwnerTurnCostUnpaired++;
        } else {
            CjguiOwnerTurnCostRow row=gCjguiOwnerTurnCostOpen;
            row.endNs=now;row.endTid=tid;
            uint64_t wall=now-row.beginNs;
            gCjguiOwnerTurnCostComplete++;
            gCjguiOwnerTurnCostWallSum+=wall;
            if (row.idleKnown && row.idleNs<=wall) {
                uint64_t work=wall-row.idleNs;
                gCjguiOwnerTurnCostIdleSum+=row.idleNs;
                gCjguiOwnerTurnCostWorkSum+=work;
                if (work>CjguiOwnerTurnCostLimitNs) gCjguiOwnerTurnCostOver16++;
                if (work>gCjguiOwnerTurnCostMaxWork) gCjguiOwnerTurnCostMaxWork=work;
            } else { row.idleKnown=false;gCjguiOwnerTurnCostUnknownIdle++; }
            if (gCjguiOwnerTurnCostRows<CJGUI_OWNER_TURN_COST_CAPACITY)
                gCjguiOwnerTurnCosts[gCjguiOwnerTurnCostRows++]=row;
            else gCjguiOwnerTurnCostLost++;
        }
        gCjguiOwnerTurnCostIsOpen=false;
    }
    pthread_mutex_unlock(&gCjguiOwnerTurnCostLock);
}
// stdout and stderr can share one destination while their stdio buffers are
// independent. Publish each complete metric line with one write, so another
// cleanup logger cannot split a row at stdout's internal buffer boundary.
static bool CjguiOwnerTurnCostWriteLine(const char *format,...) {
    char line[1024];
    va_list arguments;
    va_start(arguments,format);
    int length=vsnprintf(line,sizeof(line),format,arguments);
    va_end(arguments);
    if(length<=0 || (size_t)length>=sizeof(line))return false;
    ssize_t written=write(STDOUT_FILENO,line,(size_t)length);
    return written==length;
}
static void CjguiOwnerTurnCostExport(void) {
    if (!CjguiOwnerTurnCostEnabled()) return;
    pthread_mutex_lock(&gCjguiOwnerTurnCostLock);
    if (gCjguiOwnerTurnCostExported) {pthread_mutex_unlock(&gCjguiOwnerTurnCostLock);return;}
    gCjguiOwnerTurnCostExported=true;
    bool complete=fflush(stdout)==0 && !ferror(stdout);
    complete=CjguiOwnerTurnCostWriteLine("CJGUI_OWNER_TURN_COST_SUMMARY v=1 capacity=%u begins=%llu ends=%llu complete=%llu rows=%llu "
        "lost=%llu unpaired=%llu abandoned=%llu open=%u unknown_idle=%llu over16=%llu max_work_ns=%llu "
        "wall_sum_ns=%llu credited_idle_sum_ns=%llu known_work_sum_ns=%llu "
        "scope=original_outer_boundary_including_end_observer_tail cpu_subtracted=0 terminal_required=1\n",
        CJGUI_OWNER_TURN_COST_CAPACITY,(unsigned long long)gCjguiOwnerTurnCostBegins,
        (unsigned long long)gCjguiOwnerTurnCostEnds,(unsigned long long)gCjguiOwnerTurnCostComplete,
        (unsigned long long)gCjguiOwnerTurnCostRows,(unsigned long long)gCjguiOwnerTurnCostLost,
        (unsigned long long)gCjguiOwnerTurnCostUnpaired,(unsigned long long)gCjguiOwnerTurnCostAbandoned,
        gCjguiOwnerTurnCostIsOpen?1:0,(unsigned long long)gCjguiOwnerTurnCostUnknownIdle,
        (unsigned long long)gCjguiOwnerTurnCostOver16,(unsigned long long)gCjguiOwnerTurnCostMaxWork,
        (unsigned long long)gCjguiOwnerTurnCostWallSum,(unsigned long long)gCjguiOwnerTurnCostIdleSum,
        (unsigned long long)gCjguiOwnerTurnCostWorkSum) && complete;
    for (uint64_t i=0;complete && i<gCjguiOwnerTurnCostRows;i++) {
        CjguiOwnerTurnCostRow row=gCjguiOwnerTurnCosts[i];
        complete=CjguiOwnerTurnCostWriteLine("CJGUI_OWNER_TURN_COST v=1 ordinal=%llu turn=%llu session=%llu begin_ns=%llu end_ns=%llu "
            "credited_idle_ns=%llu idle_known=%u begin_tid=%llu end_tid=%llu\n",
            (unsigned long long)i,(unsigned long long)row.turn,(unsigned long long)row.session,
            (unsigned long long)row.beginNs,(unsigned long long)row.endNs,(unsigned long long)row.idleNs,
            row.idleKnown?1:0,(unsigned long long)row.beginTid,(unsigned long long)row.endTid);
    }
    // A complete table is a cleanup result, not an inference from a summary
    // printed before its rows. Keep the fixed row quota and all slow samples.
    if(complete)complete=CjguiOwnerTurnCostWriteLine("CJGUI_OWNER_TURN_COST_EXPORT_END v=1 rows=%llu\n",
        (unsigned long long)gCjguiOwnerTurnCostRows);
    int flushed=fflush(stdout);
    gCjguiOwnerTurnCostExportSucceeded=complete && flushed==0 && !ferror(stdout);
    if (!gCjguiOwnerTurnCostExportSucceeded) {
        const char failure[]="CJGUI_OWNER_TURN_COST_EXPORT_FAILED reason=write_or_flush\n";
        (void)write(STDERR_FILENO,failure,sizeof(failure)-1);
    }
    pthread_mutex_unlock(&gCjguiOwnerTurnCostLock);
}

static void CjguiOwnerTraceExitExport(void) {
    (void)cjgui_internal_renderer_finalize_owner_trace();
}

static void CjguiOwnerTraceEnsureExitExport(void) {
    if (atomic_load_explicit(&gCjguiOwnerTraceExitHandlerRegistrationAttempted,
            memory_order_relaxed)) return;
    const char *waitTrace = getenv("CJGUI_OWNER_WAIT_TRACE");
    if (!CjguiOwnerPhaseTraceEnabled() && !(waitTrace && strcmp(waitTrace, "1") == 0)) return;
    atomic_store_explicit(&gCjguiOwnerTraceEnabledObserved, true, memory_order_release);
    bool expected = false;
    if (atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceExitHandlerRegistrationAttempted,
            &expected, true, memory_order_acq_rel, memory_order_relaxed)) {
        if (atexit(CjguiOwnerTraceExitExport) == 0)
            atomic_store_explicit(&gCjguiOwnerTraceExitHandlerRegistered, true, memory_order_release);
    }
}

static BOOL CjguiOwnerTraceCopyToSlow(uint64_t sequence) {
    CjguiOwnerTraceRecord *source = &gCjguiOwnerTraceRecords[(sequence - 1) % CJGUI_OWNER_TRACE_CAPACITY];
    bool sourceExpected = false;
    if (!atomic_compare_exchange_strong_explicit(&source->writing, &sourceExpected, true,
            memory_order_acquire, memory_order_relaxed)) return NO;
    if (atomic_load_explicit(&source->publishedSequence, memory_order_acquire) != sequence) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        return NO;
    }
    CjguiOwnerTraceRecord *destination = &gCjguiOwnerTraceSlowRecords[
        (sequence - 1) % CJGUI_OWNER_TRACE_SLOW_CAPACITY];
    bool destinationExpected = false;
    if (!atomic_compare_exchange_strong_explicit(&destination->writing, &destinationExpected, true,
            memory_order_acquire, memory_order_relaxed)) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        return NO;
    }
    destination->sequence = source->sequence;
    destination->monoNs = source->monoNs;
    destination->cpuNs = source->cpuNs;
    destination->session = source->session;
    destination->turn = source->turn;
    destination->request = source->request;
    destination->dispatch = source->dispatch;
    destination->generation = source->generation;
    destination->span = source->span;
    destination->threadId = source->threadId;
    destination->managedThreadId = source->managedThreadId;
    destination->ownerConsumeTurn = source->ownerConsumeTurn;
    destination->ownerConsumeGeneration = source->ownerConsumeGeneration;
    destination->ownerConsumeThreadId = source->ownerConsumeThreadId;
    destination->kind = source->kind;
    destination->phase = source->phase;
    destination->cpuValid = source->cpuValid;
    atomic_store_explicit(&destination->publishedSequence, sequence, memory_order_release);
    atomic_store_explicit(&destination->writing, false, memory_order_release);
    atomic_store_explicit(&source->writing, false, memory_order_release);
    return YES;
}

static void CjguiOwnerTraceCaptureSlowWindow(uint64_t sequence, uint64_t turn) {
    uint64_t first = sequence > 2048 ? sequence - 2048 : 1;
    atomic_store_explicit(&gCjguiOwnerTraceSlowFirstSequence, first, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowLastSequence, sequence, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowDropped, 0, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowTurn, turn, memory_order_release);
    atomic_store_explicit(&gCjguiOwnerTraceSlowPostRemaining, 4096, memory_order_release);
    for (uint64_t item = first; item <= sequence; item++) {
        if (!CjguiOwnerTraceCopyToSlow(item)) {
            atomic_fetch_add_explicit(&gCjguiOwnerTraceSlowDropped, 1, memory_order_relaxed);
        }
    }
}

static void CjguiOwnerTraceCaptureInteractionTurn(uint64_t session, uint64_t turn,
    uint64_t endSequence, uint64_t workNs) {
    uint64_t originalFirst = atomic_load_explicit(&gCjguiOwnerTraceActiveStartSequence, memory_order_acquire);
    uint64_t first = originalFirst;
    uint64_t earliest = endSequence > CJGUI_OWNER_TRACE_CAPACITY ?
        endSequence - CJGUI_OWNER_TRACE_CAPACITY + 1 : 1;
    uint64_t missing = first && first < earliest ? earliest - first : 0;
    if (first < earliest) first = earliest;
    atomic_store(&gCjguiOwnerTraceInteractionNext, 0);
    atomic_store(&gCjguiOwnerTraceInteractionDropped, 0);
    atomic_store(&gCjguiOwnerTraceInteractionSourceMissing, missing);
    atomic_store(&gCjguiOwnerTraceInteractionFirst, originalFirst);
    atomic_store(&gCjguiOwnerTraceInteractionLast, endSequence);
    atomic_store(&gCjguiOwnerTraceInteractionSession, session);
    if (!originalFirst || originalFirst > endSequence) {
        atomic_fetch_add(&gCjguiOwnerTraceInteractionSourceMissing, 1);
    } else {
        for (uint64_t sequence=first; sequence<=endSequence; sequence++) {
            CjguiOwnerTraceRecord *source=&gCjguiOwnerTraceRecords[(sequence-1)%CJGUI_OWNER_TRACE_CAPACITY];
            CjguiOwnerTraceCopyToRetention(source,sequence,gCjguiOwnerTraceInteractionRecords,
                CJGUI_OWNER_TRACE_INTERACTION_CAPACITY,&gCjguiOwnerTraceInteractionNext,YES,
                &gCjguiOwnerTraceInteractionDropped,NULL);
        }
    }
    atomic_store_explicit(&gCjguiOwnerTraceInteractionTurn,turn,memory_order_release);
    atomic_store_explicit(&gCjguiOwnerTraceInteractionWorkNs,workNs,memory_order_release);
}

void cjgui_internal_renderer_owner_trace_target_begin(uint64_t session, uint64_t generation,
    uint64_t raw, uint64_t receiptNs) {
    if (!CjguiOwnerPhaseTraceEnabled() || !session || !generation || !raw || !receiptNs) return;
    CjguiOwnerTraceConfigureTargetSelector();
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    if (atomic_load(&gCjguiOwnerTraceTargetState) != 0 ||
        ((gCjguiOwnerTraceSelectorUserdata || gCjguiOwnerTraceSelectorSourcePid) &&
         (session != gCjguiOwnerTraceSelectorSession || generation != gCjguiOwnerTraceSelectorGeneration ||
          raw != gCjguiOwnerTraceSelectorSelectedRaw || receiptNs != gCjguiOwnerTraceSelectorSelectedReceipt))) {
        pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock); return;
    }
    gCjguiOwnerTraceTargetSession = session; gCjguiOwnerTraceTargetGeneration = generation;
    gCjguiOwnerTraceTargetRaw = raw; gCjguiOwnerTraceTargetRawNs = receiptNs;
    uint64_t end = atomic_load_explicit(&gCjguiOwnerTraceNextSequence, memory_order_acquire);
    uint64_t earliest = end > CJGUI_OWNER_TRACE_CAPACITY ? end - CJGUI_OWNER_TRACE_CAPACITY + 1 : 1;
    uint64_t firstAfter = 0, priorOuter = 0, missing = 0;
    for (uint64_t seq = earliest; seq <= end; seq++) {
        CjguiOwnerTraceRecord *r = &gCjguiOwnerTraceRecords[(seq - 1) % CJGUI_OWNER_TRACE_CAPACITY];
        bool unlocked = false;
        if (!atomic_compare_exchange_strong_explicit(&r->writing, &unlocked, true,
                memory_order_acquire, memory_order_relaxed)) { missing++; continue; }
        if (atomic_load_explicit(&r->publishedSequence, memory_order_acquire) != seq) {
            missing++;
        } else {
            if (!firstAfter && r->monoNs >= receiptNs) firstAfter = seq;
            if (r->monoNs <= receiptNs && r->kind == CJGUI_OWNER_TRACE_BOUNDARY &&
                r->phase == CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN) priorOuter = seq;
        }
        atomic_store_explicit(&r->writing, false, memory_order_release);
    }
    uint64_t active = atomic_load_explicit(&gCjguiOwnerTraceActiveStartSequence, memory_order_acquire);
    uint64_t first = priorOuter ? priorOuter : earliest;
    if (active && active < first) first = active;
    if (firstAfter && firstAfter < first) first = firstAfter;
    gCjguiOwnerTraceTargetFirst = first; gCjguiOwnerTraceTargetFirstAfterRaw = firstAfter;
    gCjguiOwnerTraceTargetBeginSequence = end; gCjguiOwnerTraceTargetScanMissing = missing;
    gCjguiOwnerTraceTargetRawPrefixUnknown = earliest > 1 && !priorOuter;
    atomic_store_explicit(&gCjguiOwnerTraceTargetState, 1, memory_order_release);
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
}

void cjgui_internal_renderer_owner_trace_target_bind(uint64_t session, uint64_t generation,
    uint64_t request) {
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    if (atomic_load(&gCjguiOwnerTraceTargetState) != 1 || !request ||
        session != gCjguiOwnerTraceTargetSession || generation != gCjguiOwnerTraceTargetGeneration) {
        pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock); return;
    }
    gCjguiOwnerTraceTargetRequest = request;
    atomic_store_explicit(&gCjguiOwnerTraceTargetState, 2, memory_order_release);
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
}

void cjgui_internal_renderer_owner_trace_target_accepted(uint64_t session, uint64_t generation,
    uint64_t request, uint64_t scene, uint64_t frame) {
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    if (atomic_load_explicit(&gCjguiOwnerTraceTargetState, memory_order_acquire) != 2 ||
        session != gCjguiOwnerTraceTargetSession || generation != gCjguiOwnerTraceTargetGeneration ||
        request != gCjguiOwnerTraceTargetRequest || !scene) {
        pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock); return;
    }
    gCjguiOwnerTraceTargetScene = scene; gCjguiOwnerTraceTargetFrame = frame;
    gCjguiOwnerTraceTargetAcceptedTurn = atomic_load(&gCjguiOwnerTraceCurrentTurn);
    atomic_store_explicit(&gCjguiOwnerTraceTargetState, 3, memory_order_release);
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
}

static void CjguiOwnerTraceSealTarget(uint64_t endSequence) {
    uint64_t first = gCjguiOwnerTraceTargetFirst;
    uint64_t earliest = endSequence > CJGUI_OWNER_TRACE_CAPACITY ? endSequence - CJGUI_OWNER_TRACE_CAPACITY + 1 : 1;
    uint64_t missing = first < earliest ? earliest - first : 0;
    uint64_t originalFirst = first;
    if (first < earliest) first = earliest;
    atomic_store(&gCjguiOwnerTraceInteractionNext, 0);
    atomic_store(&gCjguiOwnerTraceInteractionDropped, 0);
    atomic_store(&gCjguiOwnerTraceInteractionSourceMissing, missing + gCjguiOwnerTraceTargetScanMissing);
    atomic_store(&gCjguiOwnerTraceInteractionFirst, originalFirst);
    atomic_store(&gCjguiOwnerTraceInteractionLast, endSequence);
    atomic_store(&gCjguiOwnerTraceInteractionSession, gCjguiOwnerTraceTargetSession);
    atomic_store(&gCjguiOwnerTraceInteractionTurn, gCjguiOwnerTraceTargetAcceptedTurn);
    for (uint64_t seq = first; seq <= endSequence; seq++) {
        CjguiOwnerTraceRecord *r = &gCjguiOwnerTraceRecords[(seq - 1) % CJGUI_OWNER_TRACE_CAPACITY];
        CjguiOwnerTraceCopyToRetention(r, seq, gCjguiOwnerTraceInteractionRecords,
            CJGUI_OWNER_TRACE_INTERACTION_CAPACITY, &gCjguiOwnerTraceInteractionNext, YES,
            &gCjguiOwnerTraceInteractionDropped, NULL);
    }
    atomic_store_explicit(&gCjguiOwnerTraceTargetState, 4, memory_order_release);
}

static BOOL CjguiOwnerTraceSlowSampleHasSequence(uint64_t sequence) {
    CjguiOwnerTraceStackSample *slot = &gCjguiOwnerTraceSlowStackSamples[
        (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
    return atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == sequence;
}

static BOOL CjguiOwnerTraceRefreshTurnEndTimestamp(uint64_t sequence, uint64_t captureStartedNs) {
    CjguiOwnerTraceRecord *source = &gCjguiOwnerTraceRecords[(sequence - 1) % CJGUI_OWNER_TRACE_CAPACITY];
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&source->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) return NO;
    if (atomic_load_explicit(&source->publishedSequence, memory_order_acquire) != sequence) {
        atomic_store_explicit(&source->writing, false, memory_order_release);
        return NO;
    }
    BOOL cpuValid = NO;
    uint64_t threadId = 0;
    uint64_t cpuNs = CjguiOwnerTraceThreadCpu(&threadId, &cpuValid);
    uint64_t monoNs = CjguiOwnerTraceNanoseconds();
    source->monoNs = monoNs;
    source->cpuNs = cpuNs;
    source->threadId = threadId;
    source->cpuValid = cpuValid;
    atomic_store_explicit(&source->writing, false, memory_order_release);

    CjguiOwnerTraceRecord *slow = &gCjguiOwnerTraceSlowRecords[
        (sequence - 1) % CJGUI_OWNER_TRACE_SLOW_CAPACITY];
    expected = false;
    if (!atomic_compare_exchange_strong_explicit(&slow->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) return NO;
    if (atomic_load_explicit(&slow->publishedSequence, memory_order_acquire) == sequence) {
        slow->monoNs = monoNs;
        slow->cpuNs = cpuNs;
        slow->threadId = threadId;
        slow->cpuValid = cpuValid;
    }
    atomic_store_explicit(&slow->writing, false, memory_order_release);
    uint64_t interactionCount=MIN(atomic_load(&gCjguiOwnerTraceInteractionNext),
        (uint64_t)CJGUI_OWNER_TRACE_INTERACTION_CAPACITY);
    if (interactionCount) {
        CjguiOwnerTraceRecord *interaction=&gCjguiOwnerTraceInteractionRecords[interactionCount-1];
        expected=false;
        if (atomic_compare_exchange_strong_explicit(&interaction->writing,&expected,true,
            memory_order_acquire,memory_order_relaxed)) {
            if (atomic_load(&interaction->publishedSequence)==interactionCount && interaction->sequence==sequence) {
                interaction->monoNs=monoNs; interaction->cpuNs=cpuNs;
                interaction->threadId=threadId; interaction->cpuValid=cpuValid;
            }
            atomic_store_explicit(&interaction->writing,false,memory_order_release);
        }
    }
    if (captureStartedNs != 0 && monoNs >= captureStartedNs) {
        atomic_store_explicit(&gCjguiOwnerTraceSlowCaptureStartedNs, captureStartedNs, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerTraceSlowCaptureFinishedNs, monoNs, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerTraceSlowCaptureCostNs, monoNs - captureStartedNs, memory_order_relaxed);
    }
    return YES;
}

static const char *CjguiOwnerTraceKindName(uint32_t kind) {
    switch (kind) {
        case CJGUI_OWNER_TRACE_TURN_BEGIN: return "turn_begin";
        case CJGUI_OWNER_TRACE_TURN_END: return "turn_end";
        case CJGUI_OWNER_TRACE_PHASE_BEGIN: return "phase_begin";
        case CJGUI_OWNER_TRACE_PHASE_END: return "phase_end";
        case CJGUI_OWNER_TRACE_DISPATCH_SUBMIT: return "dispatch_submit";
        case CJGUI_OWNER_TRACE_MAIN_ENTER: return "main_enter";
        case CJGUI_OWNER_TRACE_MAIN_EXIT: return "main_exit";
        case CJGUI_OWNER_TRACE_OWNER_RETURN: return "owner_return";
        case CJGUI_OWNER_TRACE_DISPATCH_SYNC_CALL: return "dispatch_sync_call";
        case CJGUI_OWNER_TRACE_DISPATCH_SYNC_RETURN: return "dispatch_sync_return";
        case CJGUI_OWNER_TRACE_OBSERVER_READ_BEGIN: return "observer_read_begin";
        case CJGUI_OWNER_TRACE_OBSERVER_READ_END: return "observer_read_end";
        case CJGUI_OWNER_TRACE_OBSERVER_FORMAT_BEGIN: return "observer_format_begin";
        case CJGUI_OWNER_TRACE_OBSERVER_FORMAT_END: return "observer_format_end";
        case CJGUI_OWNER_TRACE_OBSERVER_WRITE_BEGIN: return "observer_write_begin";
        case CJGUI_OWNER_TRACE_OBSERVER_WRITE_END: return "observer_write_end";
        case CJGUI_OWNER_TRACE_OBSERVER_FLUSH_BEGIN: return "observer_flush_begin";
        case CJGUI_OWNER_TRACE_OBSERVER_FLUSH_END: return "observer_flush_end";
        case CJGUI_OWNER_TRACE_LEGACY_SPAN: return "legacy_span";
        case CJGUI_OWNER_TRACE_EXPORT: return "export";
        case CJGUI_OWNER_TRACE_IDLE_BEGIN: return "idle_begin";
        case CJGUI_OWNER_TRACE_IDLE_END: return "idle_end";
        case CJGUI_OWNER_TRACE_OBSERVATION_SCALAR: return "observation_scalar";
        case CJGUI_OWNER_TRACE_BOUNDARY: return "boundary";
        default: return "unknown";
    }
}

static const char *CjguiOwnerTracePhaseName(uint32_t phase) {
    switch (phase) {
        case CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT: return "refresh_settlement";
        case CJGUI_OWNER_PHASE_REFRESH_NATIVE_STATE: return "refresh_native_state";
        case CJGUI_OWNER_PHASE_REFRESH_VIEWPORT: return "refresh_viewport";
        case CJGUI_OWNER_PHASE_REFRESH_PROJECTION: return "refresh_projection";
        case CJGUI_OWNER_PHASE_OBSERVER_READ: return "observer_read";
        case CJGUI_OWNER_PHASE_OBSERVER_FORMAT: return "observer_format";
        case CJGUI_OWNER_PHASE_OBSERVER_WRITE: return "observer_write";
        case CJGUI_OWNER_PHASE_OBSERVER_FLUSH: return "observer_flush";
        case CJGUI_OWNER_PHASE_PUMP_BEFORE_IDLE: return "pump_before_idle";
        case CJGUI_OWNER_PHASE_PUMP_AFTER_IDLE: return "pump_after_idle";
        case CJGUI_OWNER_PHASE_INSTALL_DISPATCH: return "install_dispatch";
        case CJGUI_OWNER_PHASE_IDLE_WAIT: return "idle_wait";
        case CJGUI_OWNER_PHASE_ATTACH_WINDOW: return "attach_window";
        case CJGUI_OWNER_PHASE_TEXT_SESSION_OBSERVER: return "text_session_observer";
        case CJGUI_OWNER_PHASE_HOME_WHEEL: return "home_wheel";
        case CJGUI_OWNER_PHASE_HOME_VIEWPORT: return "home_viewport";
        case CJGUI_OWNER_PHASE_HOME_OBSERVER: return "home_observer";
        case CJGUI_OWNER_PHASE_COST_OBSERVER: return "cost_observer";
        case CJGUI_OWNER_PHASE_REFRESH_TOTAL: return "refresh_total";
        case CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_FIRST: return "activation_prefix_first";
        case CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_PENDING_NONE: return "activation_prefix_pending_none";
        case CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_SETTLED: return "activation_prefix_settled";
        case CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_REJECTED: return "activation_prefix_rejected";
        case CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_WORKLOAD: return "native_diagnostic_workload";
        case CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING: return "native_diagnostic_timing";
        case CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE: return "native_text_measure";
        case CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE: return "native_multiline_measure";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_BEGIN: return "native_preparation_begin";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE: return "native_preparation_node";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE: return "native_preparation_advance";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_PROMOTE: return "native_preparation_promote";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_CANCEL: return "native_preparation_cancel";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_CONFIGURE: return "native_scene_configure";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE: return "native_scene_node";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_GEOMETRY: return "native_scene_geometry";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_DISCARD: return "native_scene_discard";
        case CJGUI_OWNER_PHASE_NATIVE_TEXT_RUNS: return "native_text_runs";
        case CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_IDENTITY: return "native_semantic_identity";
        case CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_METADATA: return "native_semantic_metadata";
        case CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_CONFIGURE: return "native_command_menu_configure";
        case CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_ITEM: return "native_command_menu_item";
        case CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_COMMIT: return "native_command_menu_commit";
        case CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_CONFIGURE: return "native_data_transfer_configure";
        case CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_ITEM: return "native_data_transfer_item";
        case CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_BYTES: return "native_data_transfer_bytes";
        case CJGUI_OWNER_PHASE_NATIVE_BACKGROUND_STAGE: return "native_background_stage";
        case CJGUI_OWNER_PHASE_REFRESH_BUILD: return "refresh_build";
        case CJGUI_OWNER_PHASE_REFRESH_IDENTITY: return "refresh_identity";
        case CJGUI_OWNER_PHASE_REFRESH_CLONE: return "refresh_clone";
        case CJGUI_OWNER_PHASE_REFRESH_LAYOUT: return "refresh_layout";
        case CJGUI_OWNER_PHASE_REFRESH_PREPARE_PACKET: return "refresh_prepare_packet";
        case CJGUI_OWNER_PHASE_PLATFORM_STATE_OBSERVE: return "platform_state_observe";
        case CJGUI_OWNER_PHASE_WORKLOAD_DIAGNOSTIC_BEGIN: return "workload_diagnostic_begin";
        case CJGUI_OWNER_PHASE_WORKLOAD_DIAGNOSTIC_FINALIZE: return "workload_diagnostic_finalize";
        case CJGUI_OWNER_PHASE_DIAGNOSTIC_ENABLE: return "diagnostic_enable";
        case CJGUI_OWNER_PHASE_NATIVE_MEASUREMENT_CALLS: return "native_measurement_calls";
        case CJGUI_OWNER_PHASE_NATIVE_MEASUREMENT_ELAPSED_MS: return "native_measurement_elapsed_ms";
        case CJGUI_OWNER_PHASE_PLATFORM_REDUCE_MOTION_QUERY: return "platform_reduce_motion_query";
        case CJGUI_OWNER_PHASE_PLATFORM_COLOR_SCHEME_QUERY: return "platform_color_scheme_query";
        case CJGUI_OWNER_PHASE_PLATFORM_VISIBILITY_QUERY: return "platform_visibility_query";
        case CJGUI_OWNER_PHASE_PLATFORM_ACCENT_QUERY: return "platform_accent_query";
        case CJGUI_OWNER_PHASE_BUILD_DIAG_FORMAT: return "build_diag_format";
        case CJGUI_OWNER_PHASE_BUILD_DIAG_WRITE: return "build_diag_write";
        case CJGUI_OWNER_PHASE_BUILD_DIAG_FLUSH: return "build_diag_flush";
        case CJGUI_OWNER_PHASE_CANDIDATE_BUILD_TIMING: return "candidate_build_timing";
        case CJGUI_OWNER_PHASE_CANDIDATE_EFFECT_SCAN: return "candidate_effect_scan";
        case CJGUI_OWNER_PHASE_HOST_OWNER_PUMP: return "host_owner_pump";
        case CJGUI_OWNER_PHASE_FINALIZE_WORKLOAD_TOTAL: return "finalize_workload_total";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_RECLAIM: return "trace_watch_reclaim";
        case CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_HITS: return "measurement_cache_hits";
        case CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_EVICTIONS: return "measurement_cache_evictions";
        case CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_ENTRIES: return "measurement_cache_entries";
        case CJGUI_OWNER_PHASE_STATIC_LAYOUT_ADVANCE: return "static_layout_advance";
        case CJGUI_OWNER_PHASE_STATIC_LAYOUT_PINS: return "static_layout_pins";
        case CJGUI_OWNER_PHASE_STATIC_LAYOUT_PIN_BYTES: return "static_layout_pin_bytes";
        case CJGUI_OWNER_PHASE_PACKET_RUN_ENCODING: return "packet_run_encoding";
        case CJGUI_OWNER_PHASE_PACKET_NODE_FREEZE: return "packet_node_freeze";
        case CJGUI_OWNER_PHASE_PACKET_BEGIN_BRIDGE: return "packet_begin_bridge";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_REGISTER: return "trace_watch_register";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_CLEANUP: return "trace_watch_cleanup";
        case CJGUI_OWNER_PHASE_ACCEPTED_BINDING_PUBLICATION: return "accepted_binding_publication";
        case CJGUI_OWNER_PHASE_ACCEPTED_PENDING_FOCUS: return "accepted_pending_focus";
        case CJGUI_OWNER_PHASE_ACCEPTED_PARTICIPANT_COMMIT: return "accepted_participant_commit";
        case CJGUI_OWNER_PHASE_ACCEPTED_FOCUS_SELECTION: return "accepted_focus_selection";
        case CJGUI_OWNER_PHASE_ACCEPTED_TOTAL: return "accepted_total";
        case CJGUI_OWNER_PHASE_ACCEPTED_VIEW_PUBLICATION: return "accepted_view_publication";
        case CJGUI_OWNER_PHASE_PREPARED_RUN_INSTALL: return "prepared_run_install";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_COMMIT: return "native_scene_commit";
        case CJGUI_OWNER_PHASE_NATIVE_SCENE_RESOURCES: return "native_scene_resources";
        case CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT: return "native_frame_present";
        case CJGUI_OWNER_PHASE_NATIVE_INPUT_PUBLICATION: return "native_input_publication";
        case CJGUI_OWNER_PHASE_NATIVE_FOCUS_NODE: return "native_focus_node";
        case CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION: return "native_restore_selection";
        case CJGUI_OWNER_PHASE_NATIVE_READ_SELECTION: return "native_read_selection";
        case CJGUI_OWNER_PHASE_NATIVE_RECOVER_TEXT_PROXY: return "native_recover_text_proxy";
        case CJGUI_OWNER_PHASE_NATIVE_FORM_EVENT_TEXT: return "native_form_event_text";
        case CJGUI_OWNER_PHASE_FOCUS_INACTIVE_TEXT: return "focus_inactive_text";
        case CJGUI_OWNER_PHASE_FOCUS_PROXY_FLAGS: return "focus_proxy_flags";
        case CJGUI_OWNER_PHASE_FOCUS_PROXY_COLOR: return "focus_proxy_color";
        case CJGUI_OWNER_PHASE_FOCUS_PROXY_BODY: return "focus_proxy_body";
        case CJGUI_OWNER_PHASE_FOCUS_PROXY_SELECTION: return "focus_proxy_selection";
        case CJGUI_OWNER_PHASE_FOCUS_PROXY_POSITION: return "focus_proxy_position";
        case CJGUI_OWNER_PHASE_FOCUS_FIRST_RESPONDER: return "focus_first_responder";
        case CJGUI_OWNER_PHASE_FOCUS_COMMAND_MENU: return "focus_command_menu";
        case CJGUI_OWNER_PHASE_FOCUS_ACCESSIBILITY: return "focus_accessibility";
        case CJGUI_OWNER_PHASE_FOCUS_GPU_TEXT: return "focus_gpu_text";
        case CJGUI_OWNER_PHASE_FOCUS_CARET_DISPLAY: return "focus_caret_display";
        case CJGUI_OWNER_PHASE_FOCUS_TOTAL: return "focus_total";
        case CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION: return "projection_input_admission";
        case CJGUI_OWNER_PHASE_ACTIVE_GPU_TEXT: return "active_gpu_text";
        case CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS: return "native_display_progress";
        case CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES: return "native_diagnostic_resources";
        case CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY: return "native_diagnostic_node_geometry";
        case CJGUI_OWNER_PHASE_PREPARED_SUBMIT: return "prepared_submit";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_UNIT: return "native_preparation_unit";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE_CURSOR: return "native_preparation_node_cursor";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_SUBPHASE: return "native_preparation_subphase";
        case CJGUI_OWNER_PHASE_NATIVE_PREPARATION_TILE_CURSOR: return "native_preparation_tile_cursor";
        case CJGUI_OWNER_PHASE_TRACE_CALL_ENTRY: return "trace_call_entry";
        case CJGUI_OWNER_PHASE_TRACE_CLOCK_BEFORE: return "trace_clock_before";
        case CJGUI_OWNER_PHASE_TRACE_CLOCK_AFTER: return "trace_clock_after";
        case CJGUI_OWNER_PHASE_TRACE_MANAGED_ID_BEFORE: return "trace_managed_id_before";
        case CJGUI_OWNER_PHASE_TRACE_MANAGED_ID_AFTER: return "trace_managed_id_after";
        case CJGUI_OWNER_PHASE_TRACE_FFI_BEFORE: return "trace_ffi_before";
        case CJGUI_OWNER_PHASE_TRACE_NATIVE_ENTRY: return "trace_native_entry";
        case CJGUI_OWNER_PHASE_TRACE_FFI_RETURN: return "trace_ffi_return";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_ENTRY: return "trace_watch_entry";
        case CJGUI_OWNER_PHASE_DISPLAY_NATIVE_RETURN: return "display_native_return";
        case CJGUI_OWNER_PHASE_DISPLAY_CJ_RETURN: return "display_cj_return";
        case CJGUI_OWNER_PHASE_OWNER_FINALLY_ENTRY: return "owner_finally_entry";
        case CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN: return "owner_outer_begin";
        case CJGUI_OWNER_PHASE_OWNER_OUTER_END: return "owner_outer_end";
        case CJGUI_OWNER_PHASE_TRACE_SAMPLER_SNAPSHOT: return "trace_sampler_snapshot";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_RETIRE: return "trace_watch_retire";
        case CJGUI_OWNER_PHASE_TRACE_WATCH_TAIL: return "trace_watch_tail";
        case CJGUI_OWNER_PHASE_CARET_BLOCK_BEGIN: return "caret_block_begin";
        case CJGUI_OWNER_PHASE_CARET_BLOCK_END: return "caret_block_end";
        case CJGUI_OWNER_PHASE_WINDOW_PROGRESS_ENTRY: return "window_progress_entry";
        case CJGUI_OWNER_PHASE_DISPLAY_DIAGNOSTIC_CALLER: return "display_diagnostic_caller";
        case CJGUI_OWNER_PHASE_DISPLAY_PROJECTION_CALLER: return "display_projection_caller";
        case CJGUI_OWNER_PHASE_DISPLAY_PROGRESS_CALLER: return "display_progress_caller";
        case CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION: return "native_text_position";
        case CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_BEGIN: return "diagnostic_publish_begin";
        case CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_END: return "diagnostic_publish_end";
        case CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_BEGIN: return "diagnostic_scalar_read_begin";
        case CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_END: return "diagnostic_scalar_read_end";
        case CJGUI_OWNER_PHASE_NATIVE_SESSION_DESTROY: return "native_session_destroy";
        case CJGUI_OWNER_PHASE_SESSION_DESTROY_CJ_BEGIN: return "session_destroy_cj_begin";
        case CJGUI_OWNER_PHASE_SESSION_DESTROY_CJ_END: return "session_destroy_cj_end";
        case CJGUI_OWNER_PHASE_NATIVE_REQUEST_CLOSE: return "native_request_close";
        case CJGUI_OWNER_PHASE_REQUEST_CLOSE_CJ_BEGIN: return "request_close_cj_begin";
        case CJGUI_OWNER_PHASE_REQUEST_CLOSE_CJ_END: return "request_close_cj_end";
        case CJGUI_OWNER_PHASE_CANCEL_PREPARED_CANDIDATE_BEGIN: return "cancel_prepared_candidate_begin";
        case CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_COPIED: return "preparation_declarations_copied";
        case CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_REUSED: return "preparation_declarations_reused";
        case CJGUI_OWNER_PHASE_PREPARATION_GEOMETRY_WRITTEN: return "preparation_geometry_written";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_ABSOLUTE_DEADLINE: return "owner_wait_absolute_deadline";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EFFECTIVE_DEADLINE: return "owner_wait_effective_deadline";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_OBSERVED_REVISION: return "owner_wait_observed_revision";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_ENTRY_STATE: return "owner_wait_entry_state";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_ENTRY_READY: return "owner_wait_entry_ready";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_COND_BEGIN: return "owner_wait_cond_begin";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_COND_RETURN: return "owner_wait_cond_return";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_REVISION_CHANGED: return "owner_wait_exit_revision_changed";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_READY_EVENT: return "owner_wait_exit_ready_event";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_DEADLINE: return "owner_wait_exit_deadline";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_ERROR: return "owner_wait_exit_error";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_MAIN_THREAD: return "owner_wait_exit_main_thread";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_TICKET_REVISION: return "owner_wait_notify_ticket_revision";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_GLOBAL_REVISION: return "owner_wait_notify_global_revision";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_READY_REVISION: return "owner_wait_notify_ready_revision";
        case CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_REFRESH_DEMAND_REVISION: return "owner_wait_notify_refresh_demand_revision";
        case 170: return "sync_proxy_caret";
        case 171: return "declare_visual_caret";
        case 172: return "progress_call";
        case 173: return "anchor_reveal";
        case 174: return "projection_refresh";
        case 175: return "progress_output";
        case 176: return "selection_commit";
        case 177: return "source_prepare";
        case 178: return "selection_install";
        case 179: return "visual_parse_poll";
        case 180: return "document_save_poll";
        case 181: return "document_encoding_poll";
        case 300: return "pump_cj_native_call";
        case 301: return "pump_cj_native_return";
        case 302: return "pump_cj_idle_credited";
        case 303: return "pump_cj_sidebands_ready";
        case 304: return "pump_cj_result_ready";
        case 305: return "pump_window_return";
        case 306: return "pump_window_event_begin";
        case 307: return "pump_handoff_begin";
        case 308: return "pump_handoff_end";
        case 309: return "pump_recovery_begin";
        case 310: return "pump_recovery_end";
        case 311: return "host_platform_begin";
        case 312: return "host_platform_end";
        case 313: return "host_scheduler_begin";
        case 314: return "host_scheduler_end";
        case 315: return "host_wait_return";
        case 316: return "host_result_ready";
        case 515: return "external_request_pump_begin";
        case 516: return "external_request_pump_end";
        case 517: return "external_refresh_consume_begin";
        case 518: return "external_refresh_consume_end";
        case 317: return "pump_refused_proxy_recovery";
        case 320: return "selection_b_worker_queued";
        case 321: return "selection_b_extent";
        case 322: return "selection_b_source";
        case 323: return "selection_b_painter";
        case 324: return "selection_b_worker_terminal";
        case 325: return "selection_b_owner_ready";
        case 326: return "selection_b_spare_reused";
        case 327: return "pointer_fifo_identity";
        case 328: return "pointer_fifo_prefix";
        case 329: return "pointer_fifo_target";
        case 330: return "pointer_fifo_kind";
        case 331: return "selection_b_identity_verify";
        case 332: return "selection_b_overlay_create";
        case 333: return "selection_b_proxy_create";
        case 334: return "selection_b_proxy_attributes";
        case 335: return "selection_b_document_view";
        case 336: return "selection_b_installed_readback";
        case 337: return "selection_install_native_main";
        case 338: return "selection_capsule_discard_native";
        case 339: return "selection_owner_cancel_candidate";
        case 340: return "selection_owner_ticket_verify";
        case 341: return "selection_owner_position_candidate";
        case 342: return "selection_owner_commit_reserved";
        case 343: return "selection_owner_retirement";
        case 344: return "selection_owner_publication";
        case 345: return "selection_owner_source_handoff";
        case 346: return "selection_b_proxy_frame_limits";
        case 347: return "selection_b_proxy_input_flags";
        case 348: return "selection_b_proxy_typing_attributes";
        case 349: return "selection_b_proxy_selected_range";
        case 465: return "completed_source_owner_version";
        case 466: return "completed_source_anchor_byte";
        case 467: return "completed_source_focus_byte";
        case 359: return "dispatch_block_tail";
        case 350: return "dispatch_block_entry";
        case 351: return "dispatch_lifetime_ready";
        case 352: return "selection_install_geometry";
        case 353: return "selection_install_input_host";
        case 354: return "selection_install_retire_graph";
        case 355: return "selection_install_refresh_gpu";
        case 356: return "selection_retire_scroll_detach";
        case 357: return "selection_retire_delegate_detach";
        case 358: return "selection_retire_spare_release";
        case 360: return "product_build_mirror_statistics";
        case 361: return "product_build_projection_body";
        case 362: return "product_build_state_scene";
        case 370: return "frame_drawable_size";
        case 371: return "frame_drawable_acquire";
        case 372: return "frame_command_buffer";
        case 373: return "frame_encode_resources";
        case 374: return "frame_submit_evidence";
        case 375: return "frame_present_enqueue";
        case 376: return "frame_submit_retention";
        case 377: return "frame_command_commit";
        case 378: return "frame_accepted_publication";
        case 379: return "frame_scene_library";
        case 380: return "frame_scene_pipeline";
        case 381: return "frame_render_encoder";
        case 382: return "frame_scene_encode";
        case 383: return "frame_async_scene_library";
        case 384: return "frame_async_scene_pipeline";
        case 385: return "frame_async_image_library";
        case 386: return "frame_async_image_pipeline";
        case 387: return "frame_accepted_paint_present";
        case 390: return "renderer_create_main";
        case 391: return "renderer_create_application";
        case 392: return "renderer_create_device";
        case 393: return "renderer_create_command_queue";
        case 394: return "renderer_create_window";
        case 395: return "renderer_create_metal_view";
        case 396: return "renderer_create_content_host";
        case 397: return "renderer_create_show_window";
        case 398: return "renderer_create_session";
        case 399: return "preparation_correlation";
        case CJGUI_OWNER_PHASE_SELECTION_INSTALLED: return "selection_installed";
        case CJGUI_OWNER_PHASE_SELECTION_DRAW_ENCODED: return "selection_draw_encoded";
        case CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH: return "selection_binding_epoch";
        case CJGUI_OWNER_PHASE_SELECTION_NODE_ID: return "selection_node_id";
        case CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID: return "selection_resource_id";
        case CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION: return "selection_projection_version";
        case CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION: return "selection_proxy_generation";
        case CJGUI_OWNER_PHASE_SELECTION_REVISION: return "selection_revision";
        case CJGUI_OWNER_PHASE_SELECTION_START16: return "selection_start16";
        case CJGUI_OWNER_PHASE_SELECTION_END16: return "selection_end16";
        case CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_COUNT: return "selection_range_rect_count";
        case CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_X_MILLI: return "selection_range_rect_x_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_Y_MILLI: return "selection_range_rect_y_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_WIDTH_MILLI: return "selection_range_rect_width_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_HEIGHT_MILLI: return "selection_range_rect_height_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_X_MILLI: return "selection_caret_rect_x_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_Y_MILLI: return "selection_caret_rect_y_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_WIDTH_MILLI: return "selection_caret_rect_width_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_HEIGHT_MILLI: return "selection_caret_rect_height_milli_points";
        case CJGUI_OWNER_PHASE_SELECTION_CARET_HIDDEN: return "selection_caret_hidden";
        case CJGUI_OWNER_PHASE_SELECTION_FRAME_INDEX: return "selection_frame_index";
        case CJGUI_OWNER_PHASE_SELECTION_DRAW_OWNER_TURN: return "selection_draw_owner_turn";
        case CJGUI_OWNER_PHASE_INSTALLED_RANGE_MAIN: return "installed_range_main";
        case CJGUI_OWNER_PHASE_DESTROY_CALLEE: return "destroy_callee";
        case CJGUI_OWNER_PHASE_RANGE_CALLER: return "installed_range_caller";
        default: return "unknown";
    }
}

static uint64_t CjguiOwnerTraceThreadCpu(uint64_t *outThreadId, BOOL *outValid) {
    uint64_t threadId = 0;
    bool idValid = pthread_threadid_np(NULL, &threadId) == 0 && threadId != 0;
    if (outThreadId) *outThreadId = idValid ? threadId : UINT64_MAX;
    if (outValid) *outValid = NO;
    thread_basic_info_data_t info = {0};
    mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
    thread_t thread = mach_thread_self();
    kern_return_t result = thread_info(thread, THREAD_BASIC_INFO, (thread_info_t)&info, &count);
    mach_port_deallocate(mach_task_self(), thread);
    if (!idValid || result != KERN_SUCCESS) return 0;
    if (outValid) *outValid = YES;
    return ((uint64_t)info.user_time.seconds + (uint64_t)info.system_time.seconds) * 1000000000ULL +
        ((uint64_t)info.user_time.microseconds + (uint64_t)info.system_time.microseconds) * 1000ULL;
}

static BOOL CjguiOwnerTraceThreadSamplesEnabled(void) {
    static _Atomic(int) enabled = -1;
    int state = atomic_load_explicit(&enabled, memory_order_acquire);
    if (state < 0) {
        const char *value = getenv("CJGUI_OWNER_THREAD_SAMPLES");
        int resolved = CjguiOwnerPhaseTraceEnabled() && value && strcmp(value, "1") == 0 ? 1 : 0;
        int expected = -1;
        atomic_compare_exchange_strong_explicit(&enabled, &expected, resolved,
            memory_order_release, memory_order_relaxed);
        state = atomic_load_explicit(&enabled, memory_order_acquire);
    }
    return state != 0;
}

static uint64_t CjguiOwnerTraceThreadInfoCpu(const thread_basic_info_data_t *info) {
    return ((uint64_t)info->user_time.seconds + (uint64_t)info->system_time.seconds) * 1000000000ULL +
        ((uint64_t)info->user_time.microseconds + (uint64_t)info->system_time.microseconds) * 1000ULL;
}

static void CjguiOwnerTraceCaptureThread(CjguiOwnerTraceStackSample *sample, thread_t target,
    uint8_t role, uint64_t expectedThreadId) {
    sample->role = role;
    sample->pid = (uint64_t)getpid();
    sample->startedNs = CjguiOwnerTraceNanoseconds();
    sample->threadId = UINT64_MAX;
    sample->expectedThreadId = expectedThreadId ? expectedThreadId : UINT64_MAX;
    sample->runState = -1;
    sample->infoStatus = KERN_FAILURE;
    sample->suspendStatus = KERN_FAILURE;
    sample->stateStatus = KERN_FAILURE;
    sample->resumeStatus = KERN_FAILURE;
    sample->frameStatus = KERN_FAILURE;
    sample->frameModel = 0;

    sample->infoStartedNs = CjguiOwnerTraceNanoseconds();
    thread_identifier_info_data_t identifier = {0};
    mach_msg_type_number_t identifierCount = THREAD_IDENTIFIER_INFO_COUNT;
    kern_return_t identifierResult = thread_info(target, THREAD_IDENTIFIER_INFO,
        (thread_info_t)&identifier, &identifierCount);
    sample->observedThreadId = identifierResult == KERN_SUCCESS ? identifier.thread_id : UINT64_MAX;
    if (identifierResult == KERN_SUCCESS) sample->threadId = identifier.thread_id;
    if (expectedThreadId != 0 && sample->threadId != expectedThreadId)
        sample->threadId = UINT64_MAX;

    thread_basic_info_data_t basic = {0};
    mach_msg_type_number_t basicCount = THREAD_BASIC_INFO_COUNT;
    sample->infoStatus = thread_info(target, THREAD_BASIC_INFO,
        (thread_info_t)&basic, &basicCount);
    if (sample->infoStatus == KERN_SUCCESS) {
        sample->runState = basic.run_state;
        sample->cpuNs = CjguiOwnerTraceThreadInfoCpu(&basic);
        sample->cpuValid = sample->threadId != UINT64_MAX;
    }
    sample->infoFinishedNs = CjguiOwnerTraceNanoseconds();
    sample->infoIntervalValid = sample->infoStartedNs != 0 &&
        sample->infoFinishedNs >= sample->infoStartedNs;

#if defined(__arm64__)
    arm_thread_state64_t armState = {0};
    mach_msg_type_number_t armStateCount = ARM_THREAD_STATE64_COUNT;
#elif defined(__x86_64__)
    x86_thread_state64_t x86State = {0};
    mach_msg_type_number_t x86StateCount = x86_THREAD_STATE64_COUNT;
#endif
    sample->suspendStatus = thread_suspend(target);
    if (sample->suspendStatus == KERN_SUCCESS) {
        // Keep the suspended interval limited to one register-state API call.
        // No memory reads, unwinding, allocation, formatting, or locks happen
        // before the matching resume.
        uint64_t suspendReturnedTicks = mach_absolute_time();
        uint64_t stateStartedTicks = UINT64_MAX;
        uint64_t stateFinishedTicks = UINT64_MAX;
#if defined(__arm64__)
        stateStartedTicks = mach_absolute_time();
        sample->stateStatus = thread_get_state(target, ARM_THREAD_STATE64,
            (thread_state_t)&armState, &armStateCount);
        stateFinishedTicks = mach_absolute_time();
#elif defined(__x86_64__)
        stateStartedTicks = mach_absolute_time();
        sample->stateStatus = thread_get_state(target, x86_THREAD_STATE64,
            (thread_state_t)&x86State, &x86StateCount);
        stateFinishedTicks = mach_absolute_time();
#else
        sample->stateStatus = KERN_NOT_SUPPORTED;
#endif
        sample->resumeStatus = thread_resume(target);
        if (sample->resumeStatus != KERN_SUCCESS) sample->resumeStatus = thread_resume(target);
        uint64_t resumedAtTicks = mach_absolute_time();
        if (sample->resumeStatus == KERN_SUCCESS) {
            mach_timebase_info_data_t timebase = {0};
            if (mach_timebase_info(&timebase) == KERN_SUCCESS && timebase.denom != 0 &&
                resumedAtTicks >= suspendReturnedTicks) {
                sample->suspendNs = (uint64_t)(((__uint128_t)(resumedAtTicks - suspendReturnedTicks) *
                    timebase.numer) / timebase.denom);
                sample->registerPauseStartedNs = (uint64_t)(((__uint128_t)suspendReturnedTicks *
                    timebase.numer) / timebase.denom);
                sample->registerPauseFinishedNs = (uint64_t)(((__uint128_t)resumedAtTicks *
                    timebase.numer) / timebase.denom);
                sample->pauseValid = 1;
                sample->registerPauseIntervalValid = 1;
                atomic_fetch_add_explicit(&gCjguiOwnerTraceSamplePauseNs, sample->suspendNs,
                    memory_order_relaxed);
                if (stateStartedTicks != UINT64_MAX && stateFinishedTicks != UINT64_MAX &&
                    stateFinishedTicks >= stateStartedTicks) {
                    sample->registerStateStartedNs = (uint64_t)(((__uint128_t)stateStartedTicks *
                        timebase.numer) / timebase.denom);
                    sample->registerStateFinishedNs = (uint64_t)(((__uint128_t)stateFinishedTicks *
                        timebase.numer) / timebase.denom);
                    sample->registerStateIntervalValid = 1;
                }
            }
        }
        if (!sample->pauseValid)
            atomic_fetch_add_explicit(&gCjguiOwnerTraceSamplePauseUnknown, 1, memory_order_relaxed);
#if defined(__arm64__)
        if (sample->stateStatus == KERN_SUCCESS) {
            arm_thread_state64_ptrauth_strip(armState);
            sample->pc = arm_thread_state64_get_pc(armState);
            sample->fp = arm_thread_state64_get_fp(armState);
            sample->sp = arm_thread_state64_get_sp(armState);
            sample->frames[0] = sample->pc;
            sample->frameCount = sample->pc != 0 ? 1 : 0;
            uint64_t linkRegister = arm_thread_state64_get_lr(armState);
            if (sample->frameCount == 1 && linkRegister != 0)
                sample->frames[sample->frameCount++] = linkRegister;
            sample->frameModel = 1; // PC and LR from the same ARM64 register snapshot.
        }
#elif defined(__x86_64__)
        if (sample->stateStatus == KERN_SUCCESS) {
            sample->pc = x86State.__rip;
            sample->fp = x86State.__rbp;
            sample->sp = x86State.__rsp;
            sample->frames[0] = sample->pc;
            sample->frameCount = sample->pc != 0 ? 1 : 0;
            sample->frameModel = 2; // x86_64 has no link register in this state flavor.
        }
#endif
        if (sample->stateStatus == KERN_SUCCESS && sample->frameCount > 0)
            sample->frameStatus = KERN_SUCCESS;
    } else {
        atomic_fetch_add_explicit(&gCjguiOwnerTraceSamplePauseUnknown, 1, memory_order_relaxed);
    }
    sample->finishedNs = CjguiOwnerTraceNanoseconds();
}

static void CjguiOwnerTracePublishStackSample(CjguiOwnerTraceStackSample *sample) {
    uint64_t sequence = atomic_fetch_add_explicit(&gCjguiOwnerTraceSampleSequence, 1,
        memory_order_relaxed) + 1;
    CjguiOwnerTraceStackSample *slot = &gCjguiOwnerTraceStackSamples[
        (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) {
        atomic_fetch_add_explicit(&gCjguiOwnerTraceSampleDropped, 1, memory_order_relaxed);
        return;
    }
    if (sequence > CJGUI_OWNER_TRACE_SAMPLE_CAPACITY)
        atomic_fetch_add_explicit(&gCjguiOwnerTraceSampleOverwritten, 1, memory_order_relaxed);
    sample->sequence = sequence;
    memcpy(&slot->sequence, &sample->sequence,
        sizeof(*sample) - offsetof(CjguiOwnerTraceStackSample, sequence));
    atomic_store_explicit(&slot->publishedSequence, sequence, memory_order_release);
    atomic_store_explicit(&slot->writing, false, memory_order_release);
}

static void CjguiOwnerTraceCaptureSlowStackSamples(uint64_t turn) {
    uint64_t last = atomic_load_explicit(&gCjguiOwnerTraceSampleSequence, memory_order_acquire);
    uint64_t first = last > CJGUI_OWNER_TRACE_SAMPLE_CAPACITY ?
        last - CJGUI_OWNER_TRACE_SAMPLE_CAPACITY + 1 : (last ? 1 : 0);
    uint64_t retainedFirst = 0, retainedLast = 0, retainedCount = 0, dropped = 0;
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleFirst, 0, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleLast, 0, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleCount, 0, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleDropped, 0, memory_order_relaxed);
    for (uint64_t sequence = first; sequence > 0 && sequence <= last; sequence++) {
        CjguiOwnerTraceStackSample *source = &gCjguiOwnerTraceStackSamples[
            (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
        bool expected = false;
        if (!atomic_compare_exchange_strong_explicit(&source->writing, &expected, true,
                memory_order_acquire, memory_order_relaxed)) {
            dropped++;
            continue;
        }
        if (atomic_load_explicit(&source->publishedSequence, memory_order_acquire) == sequence &&
            source->turn == turn) {
            CjguiOwnerTraceStackSample *destination = &gCjguiOwnerTraceSlowStackSamples[
                (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
            bool destinationExpected = false;
            if (atomic_compare_exchange_strong_explicit(&destination->writing, &destinationExpected, true,
                    memory_order_acquire, memory_order_relaxed)) {
                memcpy(&destination->sequence, &source->sequence,
                    sizeof(*source) - offsetof(CjguiOwnerTraceStackSample, sequence));
                atomic_store_explicit(&destination->publishedSequence, sequence, memory_order_release);
                atomic_store_explicit(&destination->writing, false, memory_order_release);
                if (retainedFirst == 0) retainedFirst = sequence;
                retainedLast = sequence;
                retainedCount++;
            } else {
                dropped++;
            }
        }
        atomic_store_explicit(&source->writing, false, memory_order_release);
    }
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleFirst, retainedFirst, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleLast, retainedLast, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleCount, retainedCount, memory_order_relaxed);
    atomic_store_explicit(&gCjguiOwnerTraceSlowSampleDropped, dropped, memory_order_relaxed);
}

static int CjguiOwnerTraceWatchPriority(const CjguiOwnerTraceWatch *watch) {
    if (watch->kind == 3) return 4; // dispatch wait
    if (watch->phase == CJGUI_OWNER_PHASE_OBSERVER_WRITE ||
        watch->phase == CJGUI_OWNER_PHASE_OBSERVER_FLUSH) return 3;
    if (watch->kind == 2) return 2; // explicit phase
    return 1; // complete owner turn
}

// The slot remains RELEASING until its unique send-right reference is actually
// returned. A sampler copy never owns another reference, and cannot free or
// overwrite a subsequent lease even when the port name happens to be equal.
static void CjguiOwnerTraceReleaseWatchSlot(int index, uint64_t lease) {
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[index];
    if (watch->leaseEpoch != lease || watch->state != CjguiTraceWatchReleasing || watch->releaseClaimed) {
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
        return;
    }
    watch->releaseClaimed = YES;
    CjguiOwnerTraceWatch retiring = *watch;
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (retiring.ownerThread != MACH_PORT_NULL)
        mach_port_deallocate(mach_task_self(), retiring.ownerThread);
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    watch = &gCjguiOwnerTraceWatches[index];
    if (watch->leaseEpoch == lease && watch->state == CjguiTraceWatchReleasing)
        memset(watch, 0, sizeof(*watch));
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (retiring.retiredNs) {
        cjgui_internal_renderer_owner_trace_boundary(retiring.session, retiring.turn,
            CJGUI_OWNER_PHASE_TRACE_WATCH_TAIL, retiring.kind, 0, lease, UINT64_MAX);
    }
}

static BOOL CjguiOwnerTraceSampleTargetReleased(const CjguiOwnerTraceStackSample *sample,
    thread_t target) {
    if (sample->suspendStatus != KERN_SUCCESS || sample->resumeStatus == KERN_SUCCESS) return YES;
    mach_port_type_t type = 0;
    return mach_port_type(mach_task_self(), target, &type) == KERN_SUCCESS &&
        (type & MACH_PORT_TYPE_DEAD_NAME) != 0;
}

static void CjguiOwnerTraceCompleteWatchSample(int index, const CjguiOwnerTraceWatch *captured,
    BOOL resolved) {
    BOOL release = NO;
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[index];
    if (watch->leaseEpoch == captured->leaseEpoch && watch->kind == captured->kind &&
        watch->key == captured->key && watch->sampling) {
        watch->sampling = NO;
        if (!resolved) {
            // Never silently return a right after an unmatched suspend. Keep
            // the bounded slot quarantined and forbid additional sampling.
            watch->active = NO;
            watch->state = CjguiTraceWatchQuarantined;
            gCjguiOwnerTraceSamplerStop = YES;
            gCjguiOwnerTraceSamplerState = CjguiTraceSamplerStopping;
            atomic_fetch_add(&gCjguiOwnerTraceResumeUnresolved, 1);
        } else if (watch->state == CjguiTraceWatchRetired) {
            watch->state = CjguiTraceWatchReleasing;
            release = YES;
        } else if (watch->state == CjguiTraceWatchSampling) {
            watch->state = CjguiTraceWatchLive;
        }
    }
    if (atomic_load(&gCjguiOwnerTraceSamplerSelectedLease) == captured->leaseEpoch) {
        atomic_store(&gCjguiOwnerTraceSamplerInFlight, 0);
        atomic_store(&gCjguiOwnerTraceSamplerSelectedLease, 0);
    }
    pthread_cond_broadcast(&gCjguiOwnerTraceWatchCondition);
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (release) CjguiOwnerTraceReleaseWatchSlot(index, captured->leaseEpoch);
#ifdef CJGUI_INTERNAL_RENDERER_TESTING
    if (gCjguiOwnerTraceCompleteHook) gCjguiOwnerTraceCompleteHook(index, captured->leaseEpoch);
#endif
}

static void *CjguiOwnerTraceSamplerMain(void *unused) {
    (void)unused;
    for (;;) {
        pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
        int selected = -1, bestPriority = 0;
        while (!gCjguiOwnerTraceSamplerStop) {
            selected = -1;
            bestPriority = 0;
            for (int index = 0; index < CJGUI_OWNER_TRACE_WATCH_CAPACITY; index++) {
                CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[index];
                if (watch->state != CjguiTraceWatchLive) continue;
                int priority = CjguiOwnerTraceWatchPriority(watch);
                if (priority > bestPriority) { selected = index; bestPriority = priority; }
            }
            if (selected >= 0) break;
            pthread_cond_wait(&gCjguiOwnerTraceWatchCondition, &gCjguiOwnerTraceWatchLock);
        }
        if (gCjguiOwnerTraceSamplerStop) {
            pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
            return NULL;
        }
        CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[selected];
        watch->sampling = YES;
        watch->state = CjguiTraceWatchSampling;
        CjguiOwnerTraceWatch captured = *watch;
        atomic_store(&gCjguiOwnerTraceSamplerSelectedLease, captured.leaseEpoch);
        atomic_store(&gCjguiOwnerTraceSamplerInFlight, 1);
        thread_t appKitThread = captured.kind == 3 ? gCjguiOwnerTraceMainThread : MACH_PORT_NULL;
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
#ifdef CJGUI_INTERNAL_RENDERER_TESTING
        if (gCjguiOwnerTraceBorrowHook) gCjguiOwnerTraceBorrowHook(selected, captured.leaseEpoch);
#endif

        CjguiOwnerTraceStackSample sample = {0};
        sample.session = captured.session;
        sample.turn = captured.turn;
        sample.request = captured.request;
        sample.dispatch = captured.dispatch;
        sample.generation = captured.generation;
        sample.span = captured.key;
        sample.phase = captured.phase;
        CjguiOwnerTraceCaptureThread(&sample, captured.ownerThread, 1,
            captured.ownerThreadId);
        CjguiOwnerTraceStackSample mainSample = {0};
        if (appKitThread != MACH_PORT_NULL && appKitThread != captured.ownerThread) {
            mainSample.session = captured.session;
            mainSample.turn = captured.turn;
            mainSample.request = captured.request;
            mainSample.dispatch = captured.dispatch;
            mainSample.generation = captured.generation;
            mainSample.span = captured.key;
            mainSample.phase = captured.phase;
            CjguiOwnerTraceCaptureThread(&mainSample, appKitThread, 2, 0);
        }
        BOOL resolved = CjguiOwnerTraceSampleTargetReleased(&sample, captured.ownerThread) &&
            (!mainSample.role || CjguiOwnerTraceSampleTargetReleased(&mainSample, appKitThread));
        pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
        watch = &gCjguiOwnerTraceWatches[selected];
        uint64_t retiredNs = watch->leaseEpoch == captured.leaseEpoch ? watch->retiredNs : UINT64_MAX;
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
        sample.watchLease = captured.leaseEpoch;
        sample.retiredNs = retiredNs;
        CjguiOwnerTracePublishStackSample(&sample);
        if (mainSample.role) {
            mainSample.watchLease = captured.leaseEpoch;
            mainSample.retiredNs = retiredNs;
            CjguiOwnerTracePublishStackSample(&mainSample);
        }
        CjguiOwnerTraceCompleteWatchSample(selected, &captured, resolved);

        struct timespec deadline = {0};
        clock_gettime(CLOCK_REALTIME, &deadline);
        deadline.tv_nsec += 4000000L;
        if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec += 1; deadline.tv_nsec -= 1000000000L; }
        pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
        if (!gCjguiOwnerTraceSamplerStop)
            pthread_cond_timedwait(&gCjguiOwnerTraceWatchCondition,
                &gCjguiOwnerTraceWatchLock, &deadline);
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceRememberMainThread(void) {
    if (!CjguiOwnerTraceThreadSamplesEnabled() || gCjguiOwnerTraceMainThread != MACH_PORT_NULL) return;
    thread_t thread = mach_thread_self();
    if (thread == MACH_PORT_NULL) return;
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    if (gCjguiOwnerTraceMainThread == MACH_PORT_NULL) gCjguiOwnerTraceMainThread = thread;
    else mach_port_deallocate(mach_task_self(), thread);
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
}

static uint64_t CjguiOwnerTraceAppendManaged(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t managedThreadId);

static void CjguiOwnerTraceBeginWatch(uint8_t kind, uint64_t key, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase,
    uint64_t managedThreadId) {
    if (!CjguiOwnerTraceThreadSamplesEnabled()) return;
    uint64_t registrationSpan = CjguiOwnerTraceAppendManaged(CJGUI_OWNER_TRACE_PHASE_BEGIN,
        session, turn, request, dispatch, generation, CJGUI_OWNER_PHASE_TRACE_WATCH_REGISTER,
        0, managedThreadId);
    thread_t ownerThread = mach_thread_self();
    if (ownerThread == MACH_PORT_NULL) {
        atomic_fetch_add(&gCjguiOwnerTraceWatchDropped, 1);
        CjguiOwnerTraceAppendManaged(CJGUI_OWNER_TRACE_PHASE_END, session, turn, request,
            dispatch, generation, CJGUI_OWNER_PHASE_TRACE_WATCH_REGISTER, registrationSpan,
            managedThreadId);
        return;
    }
    uint64_t ownerThreadId = 0;
    if (pthread_threadid_np(NULL, &ownerThreadId) != 0) ownerThreadId = UINT64_MAX;
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    if (gCjguiOwnerTraceSamplerState == CjguiTraceSamplerUnstarted) {
        if (pthread_create(&gCjguiOwnerTraceSamplerThread, NULL, CjguiOwnerTraceSamplerMain, NULL) == 0)
            gCjguiOwnerTraceSamplerStarted = YES;
        if (gCjguiOwnerTraceSamplerStarted) gCjguiOwnerTraceSamplerState = CjguiTraceSamplerRunning;
    }
    int freeIndex = -1;
    for (int index = 0; index < CJGUI_OWNER_TRACE_WATCH_CAPACITY; index++) {
        if (gCjguiOwnerTraceWatches[index].state == CjguiTraceWatchFree) { freeIndex = index; break; }
    }
    if (freeIndex >= 0 && gCjguiOwnerTraceSamplerState == CjguiTraceSamplerRunning &&
        gCjguiOwnerTraceWatchNextLease != UINT64_MAX) {
        gCjguiOwnerTraceWatches[freeIndex] = (CjguiOwnerTraceWatch){
            .active = YES, .state = CjguiTraceWatchLive,
            .leaseEpoch = gCjguiOwnerTraceWatchNextLease++,
            .kind = kind, .key = key, .session = session, .turn = turn,
            .request = request, .dispatch = dispatch, .generation = generation,
            .phase = phase, .ownerThread = ownerThread, .ownerThreadId = ownerThreadId
        };
        pthread_cond_signal(&gCjguiOwnerTraceWatchCondition);
        ownerThread = MACH_PORT_NULL;
    } else {
        atomic_fetch_add_explicit(&gCjguiOwnerTraceWatchDropped, 1, memory_order_relaxed);
    }
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (ownerThread != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), ownerThread);
    CjguiOwnerTraceAppendManaged(CJGUI_OWNER_TRACE_PHASE_END, session, turn, request,
        dispatch, generation, CJGUI_OWNER_PHASE_TRACE_WATCH_REGISTER, registrationSpan,
        managedThreadId);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceEndWatch(uint8_t kind, uint64_t key, uint64_t managedThreadId,
    uint64_t session, uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation) {
    cjgui_internal_renderer_owner_trace_boundary(session, turn,
        CJGUI_OWNER_PHASE_TRACE_WATCH_ENTRY, kind, 0, key, managedThreadId);
    if (!CjguiOwnerTraceThreadSamplesEnabled()) return;
    int releaseIndex = -1;
    uint64_t releaseLease = 0;
    // Complete caller-side retirement includes mutex acquisition and any
    // immediate port release. A sampling slot is retired without waiting;
    // its actual tail remains attributed to the same immutable lease/turn.
    uint64_t cleanupSpan = CjguiOwnerTraceAppendManaged(CJGUI_OWNER_TRACE_PHASE_BEGIN,
        session, turn, request, dispatch, generation,
        CJGUI_OWNER_PHASE_TRACE_WATCH_CLEANUP, 0, managedThreadId);
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    for (int index = 0; index < CJGUI_OWNER_TRACE_WATCH_CAPACITY; index++) {
        CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[index];
        if ((watch->state != CjguiTraceWatchLive && watch->state != CjguiTraceWatchSampling) ||
            watch->kind != kind || watch->key != key) continue;
        watch->retiredNs = CjguiOwnerTraceNanoseconds();
        watch->active = NO;
        releaseLease = watch->leaseEpoch;
        if (watch->state == CjguiTraceWatchSampling) {
            watch->state = CjguiTraceWatchRetired;
        } else {
            watch->state = CjguiTraceWatchReleasing;
            releaseIndex = index;
        }
        break;
    }
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (releaseLease)
        cjgui_internal_renderer_owner_trace_boundary(session, turn,
            CJGUI_OWNER_PHASE_TRACE_WATCH_RETIRE, kind, 0, releaseLease, managedThreadId);
    if (releaseIndex >= 0) CjguiOwnerTraceReleaseWatchSlot(releaseIndex, releaseLease);
    CjguiOwnerTraceAppendManaged(CJGUI_OWNER_TRACE_PHASE_END,
        session, turn, request, dispatch, generation,
        CJGUI_OWNER_PHASE_TRACE_WATCH_CLEANUP, cleanupSpan, managedThreadId);
}

static void CjguiOwnerTraceStopSampler(void) {
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    while (gCjguiOwnerTraceSamplerJoinOwner)
        pthread_cond_wait(&gCjguiOwnerTraceWatchCondition, &gCjguiOwnerTraceWatchLock);
    if (gCjguiOwnerTraceSamplerState == CjguiTraceSamplerStopped) {
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
        return;
    }
    BOOL join = gCjguiOwnerTraceSamplerStarted;
    if (join && pthread_equal(pthread_self(), gCjguiOwnerTraceSamplerThread)) {
        pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
        atomic_fetch_add(&gCjguiOwnerTraceResumeUnresolved, 1);
        return;
    }
    gCjguiOwnerTraceSamplerJoinOwner = YES;
    gCjguiOwnerTraceSamplerState = CjguiTraceSamplerStopping;
    gCjguiOwnerTraceSamplerStop = YES;
    atomic_store(&gCjguiOwnerTraceSamplerStoppedObserved, 1);
    pthread_cond_broadcast(&gCjguiOwnerTraceWatchCondition);
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    if (join) pthread_join(gCjguiOwnerTraceSamplerThread, NULL);
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    int releasing[CJGUI_OWNER_TRACE_WATCH_CAPACITY];
    uint64_t leases[CJGUI_OWNER_TRACE_WATCH_CAPACITY];
    int releasingCount = 0, quarantinedCount = 0;
    for (int index = 0; index < CJGUI_OWNER_TRACE_WATCH_CAPACITY; index++) {
        CjguiOwnerTraceWatch *watch = &gCjguiOwnerTraceWatches[index];
        if (watch->state == CjguiTraceWatchQuarantined) { quarantinedCount++; continue; }
        if (watch->state != CjguiTraceWatchFree) {
            watch->state = CjguiTraceWatchReleasing;
            releasing[releasingCount] = index;
            leases[releasingCount++] = watch->leaseEpoch;
        }
    }
    thread_t mainThread = gCjguiOwnerTraceMainThread;
    if (!quarantinedCount) gCjguiOwnerTraceMainThread = MACH_PORT_NULL;
    gCjguiOwnerTraceSamplerStarted = NO;
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
    for (int i = 0; i < releasingCount; i++) CjguiOwnerTraceReleaseWatchSlot(releasing[i], leases[i]);
    if (!quarantinedCount && mainThread != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), mainThread);
    pthread_mutex_lock(&gCjguiOwnerTraceWatchLock);
    gCjguiOwnerTraceSamplerState = CjguiTraceSamplerStopped;
    gCjguiOwnerTraceSamplerJoinOwner = NO;
    pthread_cond_broadcast(&gCjguiOwnerTraceWatchCondition);
    pthread_mutex_unlock(&gCjguiOwnerTraceWatchLock);
}

static const char *CjguiOwnerTraceId(uint64_t value, char buffer[32]) {
    if (value == UINT64_MAX) return "unknown";
    snprintf(buffer, 32, "%llu", (unsigned long long)value);
    return buffer;
}

static void CjguiOwnerTraceHexText(const char *source, char *destination, size_t capacity,
                                   BOOL *outTruncated) {
    static const char digits[] = "0123456789abcdef";
    size_t output = 0;
    size_t input = 0;
    if (outTruncated) *outTruncated = NO;
    if (!source || capacity < 3) {
        if (capacity > 0) destination[0] = '\0';
        return;
    }
    size_t maxBytes = (capacity - 1) / 2;
    while (source[input] != '\0' && input < maxBytes) {
        unsigned char byte = (unsigned char)source[input++];
        destination[output++] = digits[byte >> 4];
        destination[output++] = digits[byte & 0x0f];
    }
    destination[output] = '\0';
    if (outTruncated) *outTruncated = source[input] != '\0';
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceAppendAtWithOwnerIdentity(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t timestampOverride, uint64_t threadIdOverride, uint64_t ownerConsumeTurn,
    uint64_t ownerConsumeGeneration, BOOL ownerConsume, uint64_t managedThreadId) {
    uint64_t sequence = atomic_fetch_add_explicit(&gCjguiOwnerTraceNextSequence, 1,
        memory_order_relaxed) + 1;
    if (span == 0 && (kind == CJGUI_OWNER_TRACE_TURN_BEGIN || kind == CJGUI_OWNER_TRACE_PHASE_BEGIN ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_READ_BEGIN || kind == CJGUI_OWNER_TRACE_OBSERVER_FORMAT_BEGIN ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_WRITE_BEGIN || kind == CJGUI_OWNER_TRACE_OBSERVER_FLUSH_BEGIN ||
        kind == CJGUI_OWNER_TRACE_IDLE_BEGIN)) span = sequence;
    CjguiOwnerTraceRecord *slot = &gCjguiOwnerTraceRecords[(sequence - 1) % CJGUI_OWNER_TRACE_CAPACITY];
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) {
        atomic_fetch_add_explicit(&gCjguiOwnerTraceDropped, 1, memory_order_relaxed);
        return sequence;
    }
    uint64_t now = timestampOverride ? timestampOverride : CjguiOwnerTraceNanoseconds();
    // Take the event's boundary before atexit registration. On the first
    // enabled event, registration cost therefore remains inside the recorded
    // process wall and (for a begin record) inside the owner turn.
    CjguiOwnerTraceEnsureExitExport();
    BOOL cpuValid = NO;
    uint64_t threadId = 0;
    uint64_t cpuNs = timestampOverride ? 0 : CjguiOwnerTraceThreadCpu(&threadId, &cpuValid);
    if (timestampOverride) threadId = threadIdOverride ? threadIdOverride : UINT64_MAX;
    slot->sequence = sequence;
    slot->monoNs = now;
    slot->cpuNs = cpuNs;
    slot->session = session;
    slot->turn = turn;
    slot->request = request;
    slot->dispatch = dispatch;
    slot->generation = generation;
    slot->span = span;
    slot->threadId = threadId;
    slot->managedThreadId = managedThreadId != UINT64_MAX ? managedThreadId : UINT64_MAX;
    slot->ownerConsumeTurn = ownerConsume && ownerConsumeTurn != 0 && ownerConsumeTurn != UINT64_MAX
        ? ownerConsumeTurn : 0;
    slot->ownerConsumeGeneration = ownerConsume && ownerConsumeGeneration != 0 &&
        ownerConsumeGeneration != UINT64_MAX ? ownerConsumeGeneration : 0;
    slot->ownerConsumeThreadId = ownerConsume && threadId != 0 && threadId != UINT64_MAX
        ? threadId : 0;
    slot->kind = kind;
    slot->phase = phase;
    slot->cpuValid = cpuValid;
    atomic_store_explicit(&slot->publishedSequence, sequence, memory_order_release);
    atomic_store_explicit(&slot->writing, false, memory_order_release);
    uint64_t empty = 0;
    atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceFirstNs, &empty, now,
        memory_order_relaxed, memory_order_relaxed);
    BOOL outerBegin = kind == CJGUI_OWNER_TRACE_BOUNDARY &&
        phase == CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN;
    BOOL outerEnd = kind == CJGUI_OWNER_TRACE_BOUNDARY &&
        phase == CJGUI_OWNER_PHASE_OWNER_OUTER_END;
    BOOL traceTurnBegin = kind == CJGUI_OWNER_TRACE_TURN_BEGIN;
    if (outerBegin || (traceTurnBegin &&
        (session != atomic_load_explicit(&gCjguiOwnerTraceActiveSession, memory_order_relaxed) ||
         turn != atomic_load_explicit(&gCjguiOwnerTraceActiveTurn, memory_order_relaxed)))) {
        atomic_store_explicit(&gCjguiOwnerTraceActiveSession, session, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerTraceActiveTurn, turn, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerTraceActiveStartSequence, sequence, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerTraceActiveHasCriticalObservation, false, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceActiveHasDirectInput, false, memory_order_release);
    }
    // A scalar admission is emitted only after a real queued interaction is
    // consumed below. Publishing a scene/input proxy is not an input event.
    if (kind == CJGUI_OWNER_TRACE_OBSERVATION_SCALAR && phase == CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION &&
        request > 0 && generation > 0 && generation != UINT64_MAX && span > 0) {
        if (session > 0 && session <= 4) {
            if (span == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
                atomic_store(&gCjguiOwnerTracePointerGestureGeneration[session-1],generation);
                atomic_store(&gCjguiOwnerTracePointerGestureActive[session-1],true);
            } else if (span == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
                       span == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL) {
                atomic_store(&gCjguiOwnerTracePointerGestureActive[session-1],false);
            }
        }
        if (session == atomic_load(&gCjguiOwnerTraceActiveSession) && turn == atomic_load(&gCjguiOwnerTraceActiveTurn))
            atomic_store_explicit(&gCjguiOwnerTraceActiveHasDirectInput,true,memory_order_release);
    }
    // Compact budget endpoints must survive the detailed source ring, but
    // they are not user activity and must not trigger a full-turn copy.
    BOOL activityCritical = CjguiOwnerTraceIsRetentionCritical(kind, phase);
    BOOL fixedPreparationSummary = CjguiOwnerTraceIsFixedPreparationSummary(kind, phase);
    BOOL fixedWaitSummary = CjguiOwnerTraceIsFixedWaitSummary(kind, phase);
    BOOL budgetBoundary = outerBegin || outerEnd || kind == CJGUI_OWNER_TRACE_IDLE_BEGIN ||
        kind == CJGUI_OWNER_TRACE_IDLE_END;
    if (activityCritical || fixedPreparationSummary || fixedWaitSummary || budgetBoundary) {
        if (activityCritical && session == atomic_load_explicit(&gCjguiOwnerTraceActiveSession, memory_order_relaxed) &&
            turn == atomic_load_explicit(&gCjguiOwnerTraceActiveTurn, memory_order_relaxed))
            atomic_store_explicit(&gCjguiOwnerTraceActiveHasCriticalObservation, true, memory_order_release);
        uint64_t ordinal = atomic_load_explicit(&gCjguiOwnerTraceCriticalNext, memory_order_relaxed);
        if (CjguiOwnerTraceCopyToRetention(slot, sequence, gCjguiOwnerTraceCriticalRecords,
                CJGUI_OWNER_TRACE_CRITICAL_CAPACITY, &gCjguiOwnerTraceCriticalNext, NO,
                &gCjguiOwnerTraceCriticalDropped, &gCjguiOwnerTraceCriticalOverwritten)) {
            uint64_t unset = 0;
            uint64_t retainedFirst = sequence;
            if (ordinal >= CJGUI_OWNER_TRACE_CRITICAL_CAPACITY) {
                CjguiOwnerTraceRecord *oldest = &gCjguiOwnerTraceCriticalRecords[
                    (ordinal + 1) % CJGUI_OWNER_TRACE_CRITICAL_CAPACITY];
                retainedFirst = oldest->sequence;
            }
            if (ordinal < CJGUI_OWNER_TRACE_CRITICAL_CAPACITY)
                atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceCriticalFirstSequence, &unset,
                    retainedFirst, memory_order_relaxed, memory_order_relaxed);
            else
                atomic_store_explicit(&gCjguiOwnerTraceCriticalFirstSequence, retainedFirst, memory_order_relaxed);
            atomic_store_explicit(&gCjguiOwnerTraceCriticalLastSequence, sequence, memory_order_relaxed);
        }
    }
    if (outerBegin && atomic_load_explicit(&gCjguiOwnerTraceStartupState, memory_order_acquire) == 0) {
        uint8_t unseen = 0;
        if (atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceStartupState, &unseen, 3,
                memory_order_acq_rel, memory_order_relaxed)) {
            atomic_store_explicit(&gCjguiOwnerTraceStartupSession, session, memory_order_relaxed);
            atomic_store_explicit(&gCjguiOwnerTraceStartupTurn, turn, memory_order_relaxed);
            atomic_store_explicit(&gCjguiOwnerTraceStartupState, 1, memory_order_release);
        }
    }
    // The bootstrap owner call begins before a renderer token exists. Its
    // children acquire that real token during this same call. Retain the
    // bounded interval's published facts with their original identities,
    // rather than filtering out those children by the pre-create token.
    // Concurrent facts keep their own identity too; only the original outer
    // end may finish this interval. Capacity loss remains explicitly counted.
    if (atomic_load_explicit(&gCjguiOwnerTraceStartupState, memory_order_acquire) == 1) {
        (void)CjguiOwnerTraceCopyToRetention(slot, sequence, gCjguiOwnerTraceStartupRecords,
            CJGUI_OWNER_TRACE_STARTUP_CAPACITY, &gCjguiOwnerTraceStartupCount, YES,
            &gCjguiOwnerTraceStartupDropped, NULL);
        uint64_t startupCount = atomic_load_explicit(&gCjguiOwnerTraceStartupCount, memory_order_relaxed);
        if (startupCount <= CJGUI_OWNER_TRACE_STARTUP_CAPACITY) {
            uint64_t unset = 0;
            atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceStartupFirstSequence, &unset,
                sequence, memory_order_relaxed, memory_order_relaxed);
            atomic_store_explicit(&gCjguiOwnerTraceStartupLastSequence, sequence, memory_order_relaxed);
        }
        if (outerEnd &&
            session == atomic_load_explicit(&gCjguiOwnerTraceStartupSession, memory_order_relaxed) &&
            turn == atomic_load_explicit(&gCjguiOwnerTraceStartupTurn, memory_order_relaxed))
            atomic_store_explicit(&gCjguiOwnerTraceStartupState, 2, memory_order_release);
    }
    if (outerBegin || (kind == CJGUI_OWNER_TRACE_TURN_BEGIN &&
        atomic_load_explicit(&gCjguiOwnerTraceTurnStartIdentity, memory_order_acquire) != turn)) {
        atomic_store_explicit(&gCjguiOwnerTraceTurnStartNs, now, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceTurnStartIdentity, turn, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceTurnStartSession, session, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceTurnStartGeneration, generation, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceTurnStartThread, threadId, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceTurnHasOuterBegin, outerBegin, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceCurrentTurnIdleNs, 0, memory_order_release);
        atomic_store_explicit(&gCjguiOwnerTraceSharedIdleObserved,false,memory_order_release);
        atomic_store(&gCjguiOwnerTraceSharedIdleKnown,false);
        atomic_store(&gCjguiOwnerTraceSharedIdleNs,0);
    }
    BOOL capturedNow = NO;
    BOOL completeOuter = kind == CJGUI_OWNER_TRACE_BOUNDARY && phase == CJGUI_OWNER_PHASE_OWNER_OUTER_END;
    BOOL legacyEnd = kind == CJGUI_OWNER_TRACE_TURN_END &&
        !atomic_load_explicit(&gCjguiOwnerTraceTurnHasOuterBegin, memory_order_acquire);
    if (completeOuter || legacyEnd) {
        uint64_t turnStarted = atomic_load_explicit(&gCjguiOwnerTraceTurnStartNs, memory_order_acquire);
        uint64_t turnIdentity = atomic_load_explicit(&gCjguiOwnerTraceTurnStartIdentity, memory_order_acquire);
        BOOL sharedIdle=atomic_load_explicit(&gCjguiOwnerTraceSharedIdleObserved,memory_order_acquire);
        BOOL workKnown=!sharedIdle || atomic_load(&gCjguiOwnerTraceSharedIdleKnown);
        uint64_t turnIdle=sharedIdle ? atomic_load(&gCjguiOwnerTraceSharedIdleNs) :
            atomic_load_explicit(&gCjguiOwnerTraceCurrentTurnIdleNs,memory_order_acquire);
        uint64_t completedAt = CjguiOwnerTraceNanoseconds();
        BOOL legacyLive = session > 0 && session <= 4 && generation != 0 && generation != UINT64_MAX;
        BOOL sharedOuter = completeOuter && session == 0 && generation == UINT64_MAX &&
            atomic_load_explicit(&gCjguiOwnerTraceTurnHasOuterBegin,memory_order_acquire);
        BOOL sameLiveIdentity = (legacyLive || sharedOuter) &&
            session == atomic_load_explicit(&gCjguiOwnerTraceTurnStartSession, memory_order_acquire) &&
            generation == atomic_load_explicit(&gCjguiOwnerTraceTurnStartGeneration, memory_order_acquire) &&
            threadId != UINT64_MAX && threadId != 0 &&
            threadId == atomic_load_explicit(&gCjguiOwnerTraceTurnStartThread, memory_order_acquire);
        if (workKnown && sameLiveIdentity && turn != 0 && turn != UINT64_MAX && turn == turnIdentity &&
            turnStarted != 0 && completedAt >= turnStarted && completedAt-turnStarted >= turnIdle &&
            completedAt-turnStarted-turnIdle >= 16000000ULL &&
            (atomic_load_explicit(&gCjguiOwnerTraceActiveHasDirectInput,memory_order_acquire) ||
             (session > 0 && session <= 4 && atomic_load(&gCjguiOwnerTracePointerGestureActive[session-1]) &&
              atomic_load(&gCjguiOwnerTracePointerGestureGeneration[session-1]) == generation)) &&
            session == atomic_load(&gCjguiOwnerTraceActiveSession) && turn == atomic_load(&gCjguiOwnerTraceActiveTurn) &&
            completedAt-turnStarted-turnIdle > atomic_load(&gCjguiOwnerTraceInteractionWorkNs)) {
            atomic_store(&gCjguiOwnerTraceLongestInteractionTurn, turn);
            atomic_store(&gCjguiOwnerTraceLongestInteractionSession, session);
            if (atomic_load_explicit(&gCjguiOwnerTraceTargetState, memory_order_acquire) != 4) {
                CjguiOwnerTraceCaptureInteractionTurn(session,turn,sequence,completedAt-turnStarted-turnIdle);
            } else {
                atomic_store(&gCjguiOwnerTraceInteractionWorkNs, completedAt-turnStarted-turnIdle);
            }
            CjguiOwnerTraceRefreshTurnEndTimestamp(sequence,completedAt);
        }
        if (atomic_load_explicit(&gCjguiOwnerTraceTargetState, memory_order_acquire) == 3) {
            pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
            if (atomic_load(&gCjguiOwnerTraceTargetState) == 3 &&
                turn == gCjguiOwnerTraceTargetAcceptedTurn && turn != 0 && turn != UINT64_MAX) {
                CjguiOwnerTraceSealTarget(sequence);
            }
            pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
        }
        if (workKnown && sameLiveIdentity && turn != 0 && turn != UINT64_MAX && turn == turnIdentity &&
            turnStarted != 0 && completedAt >= turnStarted &&
            completedAt - turnStarted >= turnIdle &&
            completedAt - turnStarted - turnIdle >= 16000000ULL &&
            completedAt - turnStarted - turnIdle >
                atomic_load_explicit(&gCjguiOwnerTraceSlowWorkNs, memory_order_acquire) &&
            atomic_load_explicit(&gCjguiOwnerTraceSlowTurn, memory_order_acquire) != turn) {
            // Retain the largest complete owner sample, including the shared
            // session0 outer scope with its matching OS thread and end. A
            // partial scope still cannot replace a complete retained sample.
            atomic_store_explicit(&gCjguiOwnerTraceSlowWorkNs,
                completedAt - turnStarted - turnIdle, memory_order_release);
            CjguiOwnerTraceCaptureSlowWindow(sequence, turn);
            CjguiOwnerTraceCaptureSlowStackSamples(turn);
            CjguiOwnerTraceRefreshTurnEndTimestamp(sequence, completedAt);
            capturedNow = YES;
        }
    }
    if (!capturedNow && atomic_load_explicit(&gCjguiOwnerTraceSlowPostRemaining,
            memory_order_acquire) > 0) {
        if (CjguiOwnerTraceCopyToSlow(sequence)) {
            uint64_t firstSlow = atomic_load_explicit(&gCjguiOwnerTraceSlowFirstSequence, memory_order_relaxed);
            uint64_t lastSlow = atomic_load_explicit(&gCjguiOwnerTraceSlowLastSequence, memory_order_relaxed);
            if (firstSlow == 0 || sequence < firstSlow)
                atomic_store_explicit(&gCjguiOwnerTraceSlowFirstSequence, sequence, memory_order_relaxed);
            if (sequence > lastSlow)
                atomic_store_explicit(&gCjguiOwnerTraceSlowLastSequence, sequence, memory_order_relaxed);
            atomic_fetch_sub_explicit(&gCjguiOwnerTraceSlowPostRemaining, 1, memory_order_relaxed);
        } else {
            atomic_fetch_add_explicit(&gCjguiOwnerTraceSlowDropped, 1, memory_order_relaxed);
        }
    }
    if (outerEnd || legacyEnd) CjguiOwnerTraceCaptureActivityTurn(session, turn, sequence);
    return sequence;
}

static uint64_t CjguiOwnerTraceAppendAt(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t timestampOverride, uint64_t threadIdOverride) {
    return CjguiOwnerTraceAppendAtWithOwnerIdentity(kind, session, turn, request, dispatch,
        generation, phase, span, timestampOverride, threadIdOverride, 0, 0, NO, UINT64_MAX);
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceAppend(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span) {
    return CjguiOwnerTraceAppendAt(kind, session, turn, request, dispatch, generation, phase, span, 0, 0);
}

// Bounded teardown/caller facts use the existing opt-in trace ring.
// request = fixed callee boundary, span = thread CPU ns (or unknown).
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceDestroyCallee(uint64_t token,uint64_t generation,uint64_t step) {
    if (!CjguiOwnerPhaseTraceEnabled()) return;
    BOOL valid=NO;
    uint64_t cpu=CjguiOwnerTraceThreadCpu(NULL,&valid);
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,token,UINT64_MAX,
        step,0,generation,CJGUI_OWNER_PHASE_DESTROY_CALLEE,valid?cpu:UINT64_MAX);
}

static uint64_t CjguiOwnerTraceAppendManaged(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t managedThreadId) {
    return CjguiOwnerTraceAppendAtWithOwnerIdentity(kind, session, turn, request, dispatch,
        generation, phase, span, 0, 0, 0, 0, NO, managedThreadId);
}

void cjgui_internal_renderer_owner_trace_boundary(uint64_t session, uint64_t turn,
    uint32_t stage, uint32_t relatedKind, uint32_t relatedPhase, uint64_t value,
    uint64_t managedId) {
    uint64_t now = CjguiOwnerTraceNanoseconds();
    BOOL traceEnabled=CjguiOwnerPhaseTraceEnabled();
    bool costEnabled=CjguiOwnerTurnCostEnabled();
    if (!traceEnabled && !costEnabled) return;
    uint64_t threadId = UINT64_MAX;
    if (pthread_threadid_np(NULL, &threadId) != 0 || !threadId) threadId = UINT64_MAX;
    if (!turn) turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    if (costEnabled && stage!=CJGUI_OWNER_PHASE_OWNER_OUTER_END)
        CjguiOwnerTurnCostObserve(stage,session,turn,now,threadId,value);
    if (!traceEnabled) {
        if (costEnabled && stage==CJGUI_OWNER_PHASE_OWNER_OUTER_END)
            CjguiOwnerTurnCostObserve(stage,session,turn,CjguiOwnerTraceNanoseconds(),threadId,value);
        return;
    }
    uint64_t generation = UINT64_MAX, liveGeneration = 0;
    if (cjgui_internal_renderer_coordinate_lifetime(session, &liveGeneration) != 0 && liveGeneration != 0)
        generation = liveGeneration;
    (void)CjguiOwnerTraceAppendAtWithOwnerIdentity(CJGUI_OWNER_TRACE_BOUNDARY,
        session, turn, relatedKind, relatedPhase, generation, stage, value,
        now, threadId, 0, 0, NO, managedId);
    if (stage == CJGUI_OWNER_PHASE_OWNER_OUTER_END) {
        uint64_t leaseBefore = atomic_load(&gCjguiOwnerTraceSamplerSelectedLease);
        uint64_t inFlight = atomic_load(&gCjguiOwnerTraceSamplerInFlight);
        uint64_t stopped = atomic_load(&gCjguiOwnerTraceSamplerStoppedObserved);
        uint64_t leaseAfter = atomic_load(&gCjguiOwnerTraceSamplerSelectedLease);
        uint64_t snapshot = leaseBefore == leaseAfter ? ((inFlight & 1) | ((stopped & 1) << 1)) : UINT64_MAX;
        (void)CjguiOwnerTraceAppendAtWithOwnerIdentity(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
            session, turn, leaseAfter, atomic_load(&gCjguiOwnerTraceSampleSequence),
            atomic_load(&gCjguiOwnerTraceSampleDropped), CJGUI_OWNER_PHASE_TRACE_SAMPLER_SNAPSHOT,
            snapshot, CjguiOwnerTraceNanoseconds(), threadId, 0, 0, NO, UINT64_MAX);
    }
    if (costEnabled && stage==CJGUI_OWNER_PHASE_OWNER_OUTER_END)
        CjguiOwnerTurnCostObserve(stage,session,turn,CjguiOwnerTraceNanoseconds(),threadId,value);

}

uint64_t cjgui_internal_renderer_owner_trace_record(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span) {
    return cjgui_internal_renderer_owner_trace_managed_record(kind, session, turn, request,
        dispatch, generation, phase, span, UINT64_MAX, 1);
}

uint64_t cjgui_internal_renderer_owner_trace_managed_record(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span, uint64_t managedId, uint8_t withWatch) {
    if (kind == CJGUI_OWNER_TRACE_TURN_END || phase == CJGUI_OWNER_PHASE_HOST_OWNER_PUMP ||
        phase == CJGUI_OWNER_PHASE_COST_OBSERVER)
        cjgui_internal_renderer_owner_trace_boundary(session, turn,
            CJGUI_OWNER_PHASE_TRACE_NATIVE_ENTRY, kind, phase, 0, managedId);
    if (!CjguiOwnerPhaseTraceEnabled()) return 0;
    BOOL turnBegin = kind == CJGUI_OWNER_TRACE_TURN_BEGIN;
    BOOL phaseBegin = kind == CJGUI_OWNER_TRACE_PHASE_BEGIN ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_READ_BEGIN || kind == CJGUI_OWNER_TRACE_OBSERVER_FORMAT_BEGIN ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_WRITE_BEGIN || kind == CJGUI_OWNER_TRACE_OBSERVER_FLUSH_BEGIN;
    BOOL turnEnd = kind == CJGUI_OWNER_TRACE_TURN_END;
    BOOL phaseEnd = kind == CJGUI_OWNER_TRACE_PHASE_END ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_READ_END || kind == CJGUI_OWNER_TRACE_OBSERVER_FORMAT_END ||
        kind == CJGUI_OWNER_TRACE_OBSERVER_WRITE_END || kind == CJGUI_OWNER_TRACE_OBSERVER_FLUSH_END;
    if (withWatch) {
        if (turnEnd) CjguiOwnerTraceEndWatch(1, span, managedId, session, turn, request, dispatch, generation);
        if (phaseEnd) CjguiOwnerTraceEndWatch(2, span, managedId, session, turn, request, dispatch, generation);
    }
    uint64_t recorded = CjguiOwnerTraceAppendManaged(kind, session, turn, request, dispatch,
        generation, phase, span, managedId);
    if (withWatch) {
        if (turnBegin) CjguiOwnerTraceBeginWatch(1, recorded, session, turn, request, dispatch, generation, phase, managedId);
        if (phaseBegin) CjguiOwnerTraceBeginWatch(2, recorded, session, turn, request, dispatch, generation, phase, managedId);
    }
    return recorded;
}

void cjgui_internal_renderer_owner_trace_legacy_span(uint64_t session, uint64_t turn,
    uint64_t request, uint64_t generation, uint32_t phase, uint64_t started_ns) {
    if (!CjguiOwnerPhaseTraceEnabled() || started_ns == 0) return;
    uint64_t span = CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_PHASE_BEGIN, session, turn,
        request, 0, generation, phase, 0, started_ns, 0);
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, turn, request,
        0, generation, phase, span);
}

uint64_t cjgui_internal_renderer_owner_trace_dispatch_begin(uint64_t session, uint64_t turn,
    uint64_t request, uint64_t generation, uint32_t phase, uint64_t span) {
    if (!CjguiOwnerPhaseTraceEnabled()) return 0;
    uint64_t dispatch = atomic_fetch_add_explicit(&gCjguiOwnerTraceDispatchSequence, 1,
        memory_order_relaxed) + 1;
    if (request == 0) request = dispatch;
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_DISPATCH_SUBMIT, session, turn, request,
        dispatch, generation, phase, span);
    CjguiOwnerTraceBeginWatch(3, dispatch, session, turn, request, dispatch, generation, phase, UINT64_MAX);
    return dispatch;
}

void cjgui_internal_renderer_owner_trace_set_turn(uint64_t turn) {
    if (!CjguiOwnerPhaseTraceEnabled()) return;
    atomic_store_explicit(&gCjguiOwnerTraceCurrentTurn,
        turn ? turn : UINT64_MAX, memory_order_release);
}

void cjgui_internal_renderer_owner_trace_dispatch_event(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span) {
    if (dispatch != 0) {
        if (kind == CJGUI_OWNER_TRACE_OWNER_RETURN) CjguiOwnerTraceEndWatch(3, dispatch, UINT64_MAX,
            session, turn, request, dispatch, generation);
        CjguiOwnerTraceAppend(kind, session, turn, request, dispatch, generation, phase, span);
    }
}

// The call sites below already have a synchronous AppKit-main contract. When
// tracing is disabled this is exactly the original dispatch_sync path. When
// enabled, the same block is bracketed with the four existing bounded records;
// turn identity is fixed at submit and generation is read from the live atomic
// session table at submit, main entry/exit and owner return.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceDispatchSync(uint64_t session, uint64_t request,
    uint32_t phase, dispatch_block_t operation) {
    if (!CjguiOwnerPhaseTraceEnabled()) {
        dispatch_sync(dispatch_get_main_queue(), operation);
        return;
    }
    uint64_t generation = UINT64_MAX;
    uint64_t liveGeneration = 0;
    if (cjgui_internal_renderer_coordinate_lifetime(session, &liveGeneration) != 0 && liveGeneration != 0) {
        generation = liveGeneration;
    }
    uint64_t turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(
        session, turn, request, generation, phase, 0);
    if (!dispatch) {
        dispatch_sync(dispatch_get_main_queue(), operation);
        return;
    }
    if (!request) request = dispatch;
    uint64_t callThread = UINT64_MAX;
    if (pthread_threadid_np(NULL, &callThread) != 0 || !callThread) callThread = UINT64_MAX;
    // Watch registration precedes this point. These two fixed records bracket
    // the actual call, without a CPU query or a new sampler watch.
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_DISPATCH_SYNC_CALL, session, turn,
        request, dispatch, generation, phase, 0, CjguiOwnerTraceNanoseconds(), callThread);
    __block uint64_t rawBlockTailTicks=0;
    __block uint64_t blockThread=UINT64_MAX, blockGeneration=UINT64_MAX;
    dispatch_sync(dispatch_get_main_queue(), ^{
        uint64_t blockEntryAt = CjguiOwnerTraceNanoseconds();
        uint64_t mainGeneration = 0;
        uint64_t mainLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &mainGeneration);
        uint64_t lifetimeReadyAt = CjguiOwnerTraceNanoseconds();
        if (!mainLifetime || !mainGeneration) mainGeneration = UINT64_MAX;
        uint64_t mainThread = UINT64_MAX;
        if (pthread_threadid_np(NULL, &mainThread) != 0 || !mainThread) mainThread = UINT64_MAX;
        // Entry precedes the identity query. It has no validated live generation
        // yet; the dispatch id pairs it with the fresh query result below.
        CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_BOUNDARY, session, turn,
            request, dispatch, UINT64_MAX, 350, 0, blockEntryAt, mainThread);
        CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_BOUNDARY, session, turn,
            request, dispatch, mainGeneration, 351, 0, lifetimeReadyAt, mainThread);
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
            session, turn, request, dispatch, mainGeneration, phase, 0);
        operation();
        uint64_t exitGeneration = 0;
        uint64_t exitLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &exitGeneration);
        if (!exitLifetime || !exitGeneration) exitGeneration = UINT64_MAX;
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
            session, turn, request, dispatch, exitGeneration, phase, 0);
        blockThread=mainThread;blockGeneration=exitGeneration;
        // Last operation in this block: raw clock + scalar assignment only.
        // Publish/convert on the owner AFTER dispatch actually returns.
        rawBlockTailTicks=mach_absolute_time();
    });
    uint64_t returnedAt = CjguiOwnerTraceNanoseconds();
    uint64_t returnedThread = UINT64_MAX;
    if (pthread_threadid_np(NULL, &returnedThread) != 0 || !returnedThread) returnedThread = UINT64_MAX;
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_DISPATCH_SYNC_RETURN, session, turn,
        request, dispatch, generation, phase, 0, returnedAt, returnedThread);
    mach_timebase_info_data_t blockScale;
    mach_timebase_info(&blockScale);
    uint64_t blockTailNs=(uint64_t)(((__uint128_t)rawBlockTailTicks*blockScale.numer)/MAX((uint32_t)1,blockScale.denom));
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_BOUNDARY,session,turn,request,dispatch,
        blockGeneration,359,0,blockTailNs,blockThread);
    uint64_t returnGeneration = 0;
    uint64_t returnLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &returnGeneration);
    if (!returnLifetime || !returnGeneration) returnGeneration = UINT64_MAX;
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
        session, turn, request, dispatch, returnGeneration, phase, 0);
}

// text_position_v1 is part of the caret's synchronous owner turn. Capture its
// actual dispatch boundaries in the existing fixed ring, but do not register a
// sampler watch: the four timestamps must distinguish main-queue delay from
// main-thread service without adding watch setup/retirement work to this path.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceTextPositionDispatchSync(uint64_t session, uint64_t request,
    dispatch_block_t operation) {
    if (!CjguiOwnerPhaseTraceEnabled()) {
        dispatch_sync(dispatch_get_main_queue(), operation);
        return;
    }
    uint64_t generation = UINT64_MAX, liveGeneration = 0;
    if (cjgui_internal_renderer_coordinate_lifetime(session, &liveGeneration) != 0 && liveGeneration != 0)
        generation = liveGeneration;
    uint64_t turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    uint64_t dispatch = atomic_fetch_add_explicit(&gCjguiOwnerTraceDispatchSequence, 1,
        memory_order_relaxed) + 1;
    uint64_t callThread = UINT64_MAX;
    if (pthread_threadid_np(NULL, &callThread) != 0 || !callThread) callThread = UINT64_MAX;
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_DISPATCH_SYNC_CALL, session, turn,
        request, dispatch, generation, CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION, 0,
        CjguiOwnerTraceNanoseconds(), callThread);
    dispatch_sync(dispatch_get_main_queue(), ^{
        uint64_t blockEntryAt = CjguiOwnerTraceNanoseconds(); // first instruction
        uint64_t mainGeneration = 0;
        uint64_t mainLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &mainGeneration);
        if (!mainLifetime || !mainGeneration) mainGeneration = UINT64_MAX;
        uint64_t mainThread = UINT64_MAX;
        if (pthread_threadid_np(NULL, &mainThread) != 0 || !mainThread) mainThread = UINT64_MAX;
        CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_MAIN_ENTER, session, turn,
            request, dispatch, mainGeneration, CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION, 0,
            blockEntryAt, mainThread);
        operation();
        uint64_t exitGeneration = 0;
        uint64_t exitLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &exitGeneration);
        if (!exitLifetime || !exitGeneration) exitGeneration = UINT64_MAX;
        CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_MAIN_EXIT, session, turn,
            request, dispatch, exitGeneration, CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION, 0,
            CjguiOwnerTraceNanoseconds(), mainThread);
    });
    uint64_t returnThread = UINT64_MAX;
    if (pthread_threadid_np(NULL, &returnThread) != 0 || !returnThread) returnThread = UINT64_MAX;
    uint64_t returnGeneration = 0;
    uint64_t returnLifetime = cjgui_internal_renderer_coordinate_lifetime(session, &returnGeneration);
    if (!returnLifetime || !returnGeneration) returnGeneration = UINT64_MAX;
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_DISPATCH_SYNC_RETURN, session, turn,
        request, dispatch, returnGeneration, CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION, 0,
        CjguiOwnerTraceNanoseconds(), returnThread);
}

uint64_t cjgui_internal_renderer_owner_trace_ns(void) {
    if (!CjguiOwnerPhaseTraceEnabled()) return 0;
    return CjguiOwnerTraceNanoseconds();
}
uint64_t cjgui_internal_renderer_owner_clock_ns(void) { return CjguiOwnerTraceNanoseconds(); }
uint64_t cjgui_internal_renderer_owner_thread_id(void) {
    uint64_t threadId = 0;
    return pthread_threadid_np(NULL, &threadId) == 0 && threadId ? threadId : UINT64_MAX;
}
uint64_t cjgui_internal_renderer_owner_thread_cpu_ns(void) {
    BOOL valid = NO;
    return CjguiOwnerTraceThreadCpu(NULL, &valid);
}

static void CjguiOwnerTraceWriteRecord(CjguiOwnerTraceRecord *slot) {
    uint64_t recordSequence = slot->sequence;
    uint64_t monoNs = slot->monoNs, cpuNs = slot->cpuNs;
    uint64_t session = slot->session, turn = slot->turn, request = slot->request;
    uint64_t dispatch = slot->dispatch, generation = slot->generation, span = slot->span;
    uint64_t threadId = slot->threadId;
    uint64_t managedThreadId = slot->managedThreadId;
    uint64_t ownerConsumeTurn = slot->ownerConsumeTurn;
    uint64_t ownerConsumeGeneration = slot->ownerConsumeGeneration;
    uint64_t ownerConsumeThreadId = slot->ownerConsumeThreadId;
    uint32_t kind = slot->kind, phase = slot->phase;
    uint8_t cpuValid = slot->cpuValid;
    char sessionText[32], turnText[32], requestText[32], dispatchText[32];
    char generationText[32], spanText[32], threadText[32], managedThreadText[32], cpuText[32];
    char requestTurnText[32], requestGenerationText[32];
    char ownerTurnText[32], ownerGenerationText[32], ownerThreadText[32];
    fprintf(stderr, "CJGUI_OWNER_TRACE v=1 seq=%llu kind=%s pid=%d session=%s turn=%s request=%s dispatch=%s generation=%s span=%s phase=%s phase_id=%u mono_ns=%llu tid=%s managed_tid=%s cpu_ns=%s cpu_valid=%u request_turn=%s request_generation=%s owner_consume_turn=%s owner_consume_generation=%s owner_consume_tid=%s\n",
        (unsigned long long)recordSequence, CjguiOwnerTraceKindName(kind), getpid(),
        CjguiOwnerTraceId(session, sessionText), CjguiOwnerTraceId(turn, turnText),
        CjguiOwnerTraceId(request, requestText), CjguiOwnerTraceId(dispatch, dispatchText),
        CjguiOwnerTraceId(generation, generationText), CjguiOwnerTraceId(span, spanText),
        CjguiOwnerTracePhaseName(phase), phase,
        (unsigned long long)monoNs, CjguiOwnerTraceId(threadId, threadText),
        CjguiOwnerTraceId(managedThreadId, managedThreadText),
        cpuValid ? CjguiOwnerTraceId(cpuNs, cpuText) : "unknown", cpuValid,
        CjguiOwnerTraceId(turn, requestTurnText),
        CjguiOwnerTraceId(generation, requestGenerationText),
        CjguiOwnerTraceId(ownerConsumeTurn, ownerTurnText),
        CjguiOwnerTraceId(ownerConsumeGeneration, ownerGenerationText),
        CjguiOwnerTraceId(ownerConsumeThreadId, ownerThreadText));
}

static void CjguiOwnerTraceWriteStackSample(CjguiOwnerTraceStackSample *sample) {
    char sessionText[32], turnText[32], requestText[32], dispatchText[32];
    char generationText[32], spanText[32], threadText[32], expectedThreadText[32], cpuText[32], pauseText[32];
    char frameText[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES][32];
    char imageBaseText[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES][32];
    char symbolAddressText[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES][32];
    char infoStartedText[32], infoFinishedText[32];
    char registerPauseStartedText[32], registerPauseFinishedText[32];
    char registerStateStartedText[32], registerStateFinishedText[32];
    char imagePathHex[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES][257];
    char symbolHex[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES][257];
    int32_t symbolStatus[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES] = {-1, -1};
    BOOL imagePathTruncated[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES] = {NO, NO};
    BOOL symbolTruncated[CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES] = {NO, NO};
    CjguiOwnerTraceId(sample->infoStartedNs, infoStartedText);
    CjguiOwnerTraceId(sample->infoFinishedNs, infoFinishedText);
    CjguiOwnerTraceId(sample->registerPauseStartedNs, registerPauseStartedText);
    CjguiOwnerTraceId(sample->registerPauseFinishedNs, registerPauseFinishedText);
    CjguiOwnerTraceId(sample->registerStateStartedNs, registerStateStartedText);
    CjguiOwnerTraceId(sample->registerStateFinishedNs, registerStateFinishedText);
    for (uint32_t index = 0; index < CJGUI_OWNER_TRACE_SAMPLE_MAX_FRAMES; index++) {
        uint64_t imageBase = UINT64_MAX, symbolAddress = UINT64_MAX;
        if (index < sample->frameCount)
            snprintf(frameText[index], sizeof(frameText[index]), "0x%llx", (unsigned long long)sample->frames[index]);
        else snprintf(frameText[index], sizeof(frameText[index]), "unknown");
        snprintf(imageBaseText[index], sizeof(imageBaseText[index]), "unknown");
        snprintf(imagePathHex[index], sizeof(imagePathHex[index]), "unknown");
        snprintf(symbolAddressText[index], sizeof(symbolAddressText[index]), "unknown");
        snprintf(symbolHex[index], sizeof(symbolHex[index]), "unknown");
        if (index < sample->frameCount) {
            Dl_info symbol = {0};
            if (dladdr((const void *)(uintptr_t)sample->frames[index], &symbol) != 0) {
                symbolStatus[index] = 0;
                if (symbol.dli_fbase) imageBase = (uint64_t)(uintptr_t)symbol.dli_fbase;
                if (symbol.dli_saddr) symbolAddress = (uint64_t)(uintptr_t)symbol.dli_saddr;
                if (symbol.dli_fname)
                    CjguiOwnerTraceHexText(symbol.dli_fname, imagePathHex[index],
                        sizeof(imagePathHex[index]), &imagePathTruncated[index]);
                if (symbol.dli_sname)
                    CjguiOwnerTraceHexText(symbol.dli_sname, symbolHex[index],
                        sizeof(symbolHex[index]), &symbolTruncated[index]);
            }
        }
        CjguiOwnerTraceId(imageBase, imageBaseText[index]);
        CjguiOwnerTraceId(symbolAddress, symbolAddressText[index]);
    }
    const char *frameModel = sample->frameModel == 1 ? "register_pc_lr" :
        sample->frameModel == 2 ? "register_pc_only" : "unknown";
    uint32_t frameLimit = sample->frameModel == 1 ? 2 : sample->frameModel == 2 ? 1 : 0;
    fprintf(stderr, "CJGUI_OWNER_TRACE v=1 kind=stack_sample sample_seq=%llu pid=%llu session=%s turn=%s request=%s dispatch=%s generation=%s span=%s phase_id=%u role=%s tid=%s expected_tid=%s started_ns=%llu finished_ns=%llu sample_wall_ns=%llu info_started_ns=%s info_finished_ns=%s info_interval_valid=%u register_pause_started_ns=%s register_pause_finished_ns=%s register_pause_interval_valid=%u register_state_started_ns=%s register_state_finished_ns=%s register_state_interval_valid=%u target_pause_ns=%s target_pause_valid=%u run_state=%d cpu_ns=%s cpu_valid=%u pc=0x%llx fp=0x%llx sp=0x%llx info_status=%d suspend_status=%d state_status=%d resume_status=%d frame_status=%d frame_model=%s frame_limit=%u frame_complete=0 frame_count=%u frame0=%s frame0_image_base=%s frame0_image_path_hex=%s frame0_image_path_truncated=%u frame0_symbol_hex=%s frame0_symbol_truncated=%u frame0_symbol_address=%s frame0_symbol_status=%d frame1=%s frame1_image_base=%s frame1_image_path_hex=%s frame1_image_path_truncated=%u frame1_symbol_hex=%s frame1_symbol_truncated=%u frame1_symbol_address=%s frame1_symbol_status=%d observed_tid=%llu watch_lease=%llu retired_ns=%llu sample_scope=%s\n",
        (unsigned long long)sample->sequence,
        (unsigned long long)sample->pid,
        CjguiOwnerTraceId(sample->session, sessionText), CjguiOwnerTraceId(sample->turn, turnText),
        CjguiOwnerTraceId(sample->request, requestText), CjguiOwnerTraceId(sample->dispatch, dispatchText),
        CjguiOwnerTraceId(sample->generation, generationText), CjguiOwnerTraceId(sample->span, spanText),
        sample->phase, sample->role == 1 ? "owner" : "appkit",
        CjguiOwnerTraceId(sample->threadId, threadText),
        CjguiOwnerTraceId(sample->expectedThreadId, expectedThreadText),
        (unsigned long long)sample->startedNs, (unsigned long long)sample->finishedNs,
        (unsigned long long)(sample->finishedNs >= sample->startedNs ? sample->finishedNs - sample->startedNs : 0),
        sample->infoIntervalValid ? infoStartedText : "unknown",
        sample->infoIntervalValid ? infoFinishedText : "unknown", sample->infoIntervalValid,
        sample->registerPauseIntervalValid ? registerPauseStartedText : "unknown",
        sample->registerPauseIntervalValid ? registerPauseFinishedText : "unknown",
        sample->registerPauseIntervalValid,
        sample->registerStateIntervalValid ? registerStateStartedText : "unknown",
        sample->registerStateIntervalValid ? registerStateFinishedText : "unknown",
        sample->registerStateIntervalValid,
        sample->pauseValid ? CjguiOwnerTraceId(sample->suspendNs, pauseText) : "unknown",
        sample->pauseValid, sample->runState,
        sample->cpuValid ? CjguiOwnerTraceId(sample->cpuNs, cpuText) : "unknown", sample->cpuValid,
        (unsigned long long)sample->pc, (unsigned long long)sample->fp, (unsigned long long)sample->sp,
        sample->infoStatus, sample->suspendStatus, sample->stateStatus, sample->resumeStatus,
        sample->frameStatus, frameModel, frameLimit, sample->frameCount,
        frameText[0], imageBaseText[0], imagePathHex[0], imagePathTruncated[0],
        symbolHex[0], symbolTruncated[0], symbolAddressText[0], symbolStatus[0],
        frameText[1], imageBaseText[1], imagePathHex[1], imagePathTruncated[1],
        symbolHex[1], symbolTruncated[1], symbolAddressText[1], symbolStatus[1],
        (unsigned long long)sample->observedThreadId, (unsigned long long)sample->watchLease,
        (unsigned long long)sample->retiredNs,
        sample->retiredNs == UINT64_MAX || !sample->registerStateIntervalValid ? "unknown" :
        !sample->retiredNs || sample->registerStateFinishedNs <= sample->retiredNs ? "live" :
        sample->registerStateStartedNs >= sample->retiredNs ? "late" : "straddling");
}

static BOOL CjguiOwnerTracePeekRetainedSequence(CjguiOwnerTraceRecord *records, uint64_t ordinal,
    uint32_t capacity, uint64_t *outSequence) {
    CjguiOwnerTraceRecord *slot = &records[ordinal % capacity];
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) return NO;
    BOOL valid = atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == ordinal + 1;
    if (valid) *outSequence = slot->sequence;
    atomic_store_explicit(&slot->writing, false, memory_order_release);
    return valid;
}

static void CjguiOwnerTraceWriteRetainedRecord(CjguiOwnerTraceRecord *records, uint64_t ordinal,
    uint32_t capacity, uint64_t sequence, uint64_t firstMainSequence, uint64_t slowFirst, uint64_t slowLast) {
    CjguiOwnerTraceRecord *slot = &records[ordinal % capacity];
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
            memory_order_acquire, memory_order_relaxed)) return;
    if (atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == ordinal + 1 &&
        slot->sequence < firstMainSequence &&
        !(slowFirst > 0 && slot->sequence >= slowFirst && slot->sequence <= slowLast) &&
        slot->sequence == sequence) {
        CjguiOwnerTraceWriteRecord(slot);
    }
    atomic_store_explicit(&slot->writing, false, memory_order_release);
}

static void CjguiOwnerTraceExportRetainedRecords(uint64_t firstMainSequence,
    uint64_t slowFirst, uint64_t slowLast, uint64_t startupCount, uint64_t activityFirstOrdinal,
    uint64_t activityNext, uint64_t criticalFirstOrdinal, uint64_t criticalNext) {
    uint64_t cursors[4] = {0, activityFirstOrdinal, criticalFirstOrdinal,0};
    uint64_t limits[4] = {startupCount, activityNext, criticalNext,MIN(atomic_load(&gCjguiOwnerTraceInteractionNext),(uint64_t)CJGUI_OWNER_TRACE_INTERACTION_CAPACITY)};
    uint32_t capacities[4] = {CJGUI_OWNER_TRACE_STARTUP_CAPACITY,
        CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY, CJGUI_OWNER_TRACE_CRITICAL_CAPACITY,CJGUI_OWNER_TRACE_INTERACTION_CAPACITY};
    CjguiOwnerTraceRecord *rings[4] = {gCjguiOwnerTraceStartupRecords,
        gCjguiOwnerTraceActivityRecords, gCjguiOwnerTraceCriticalRecords,gCjguiOwnerTraceInteractionRecords};
    while (YES) {
        uint64_t nextSequence[4] = {UINT64_MAX, UINT64_MAX, UINT64_MAX,UINT64_MAX};
        for (uint32_t ring = 0; ring < 4; ring++) {
            while (cursors[ring] < limits[ring] &&
                !CjguiOwnerTracePeekRetainedSequence(rings[ring], cursors[ring], capacities[ring],
                    &nextSequence[ring])) cursors[ring]++;
        }
        uint64_t smallest = MIN(MIN(nextSequence[0],nextSequence[1]),MIN(nextSequence[2],nextSequence[3]));
        if (smallest == UINT64_MAX) break;
        BOOL wroteSequence = NO;
        for (uint32_t ring = 0; ring < 4; ring++) {
            if (nextSequence[ring] != smallest) continue;
            if (!wroteSequence) {
                CjguiOwnerTraceWriteRetainedRecord(rings[ring], cursors[ring], capacities[ring],
                    smallest, firstMainSequence, slowFirst, slowLast);
                wroteSequence = YES;
            }
            cursors[ring]++;
        }
    }
}

void cjgui_internal_renderer_owner_trace_export(void) {
    CjguiOwnerTraceEnsureExitExport();
    if (!atomic_load_explicit(&gCjguiOwnerTraceEnabledObserved, memory_order_acquire)) return;
    bool expected = false;
    if (!atomic_compare_exchange_strong_explicit(&gCjguiOwnerTraceExportStarted, &expected, true,
            memory_order_acq_rel, memory_order_relaxed)) return;
    pthread_mutex_lock(&gCjguiOwnerTraceExportLock);
    gCjguiOwnerTraceExportThread = pthread_self();
    atomic_store(&gCjguiOwnerTraceExportState, 1);
    pthread_mutex_unlock(&gCjguiOwnerTraceExportLock);
    uint64_t exportStarted = CjguiOwnerTraceNanoseconds();
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_EXPORT, UINT64_MAX, UINT64_MAX, 0,
        0, 0, CJGUI_OWNER_PHASE_UNKNOWN, 0);
    uint64_t last = atomic_load_explicit(&gCjguiOwnerTraceNextSequence, memory_order_acquire);
    uint64_t first = last > CJGUI_OWNER_TRACE_CAPACITY ? last - CJGUI_OWNER_TRACE_CAPACITY + 1 : 1;
    uint64_t slowFirst = atomic_load_explicit(&gCjguiOwnerTraceSlowFirstSequence, memory_order_acquire);
    uint64_t slowLast = atomic_load_explicit(&gCjguiOwnerTraceSlowLastSequence, memory_order_acquire);
    uint64_t slowBeforeRingEnd = first > 0 ? first - 1 : 0;
    CjguiOwnerTraceConfigureTargetSelector();
    pthread_mutex_lock(&gCjguiOwnerTraceTargetLock);
    uint32_t targetState = atomic_load_explicit(&gCjguiOwnerTraceTargetState, memory_order_acquire);
    if (targetState || gCjguiOwnerTraceSelectorUserdata || gCjguiOwnerTraceSelectorSourcePid) {
        fprintf(stderr, "CJGUI_OWNER_TRACE v=1 kind=target_retention mode=target selector=%s event_userdata=%llu expected_source_pid=%llu state=%u session=%llu generation=%llu raw=%llu raw_receipt_ns=%llu first_seq=%llu first_after_raw_seq=%llu begin_seq=%llu scan_missing=%llu raw_prefix_unknown=%u request=%llu accepted_scene=%llu accepted_frame=%llu accepted_turn=%llu longest_turn=%llu longest_session=%llu longest_work_ns=%llu capacity=%u\n",
            gCjguiOwnerTraceSelectorUserdata ? "event_userdata" : (gCjguiOwnerTraceSelectorSourcePid ? "source_pid" : "raw"),
            (unsigned long long)gCjguiOwnerTraceSelectorUserdata,
            (unsigned long long)gCjguiOwnerTraceSelectorSourcePid, targetState,
            (unsigned long long)(targetState ? gCjguiOwnerTraceTargetSession : gCjguiOwnerTraceSelectorSession),
            (unsigned long long)(targetState ? gCjguiOwnerTraceTargetGeneration : gCjguiOwnerTraceSelectorGeneration),
            (unsigned long long)(targetState ? gCjguiOwnerTraceTargetRaw : gCjguiOwnerTraceSelectorSelectedRaw),
            (unsigned long long)(targetState ? gCjguiOwnerTraceTargetRawNs : gCjguiOwnerTraceSelectorSelectedReceipt),
            (unsigned long long)gCjguiOwnerTraceTargetFirst,
            (unsigned long long)gCjguiOwnerTraceTargetFirstAfterRaw,
            (unsigned long long)gCjguiOwnerTraceTargetBeginSequence,
            (unsigned long long)gCjguiOwnerTraceTargetScanMissing, gCjguiOwnerTraceTargetRawPrefixUnknown ? 1u : 0u,
            (unsigned long long)gCjguiOwnerTraceTargetRequest, (unsigned long long)gCjguiOwnerTraceTargetScene,
            (unsigned long long)gCjguiOwnerTraceTargetFrame, (unsigned long long)gCjguiOwnerTraceTargetAcceptedTurn,
            (unsigned long long)atomic_load(&gCjguiOwnerTraceLongestInteractionTurn),
            (unsigned long long)atomic_load(&gCjguiOwnerTraceLongestInteractionSession),
            (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionWorkNs), CJGUI_OWNER_TRACE_INTERACTION_CAPACITY);
    }
    pthread_mutex_unlock(&gCjguiOwnerTraceTargetLock);
    fprintf(stderr,"CJGUI_OWNER_TRACE v=1 kind=interaction_retention capacity=%u session=%llu turn=%llu first_seq=%llu last_seq=%llu records=%llu dropped=%llu source_missing=%llu work_ns=%llu allocation_scope=partition_of_original_activity16384\n",
        CJGUI_OWNER_TRACE_INTERACTION_CAPACITY,(unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionSession),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionTurn),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionFirst),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionLast),
        (unsigned long long)MIN(atomic_load(&gCjguiOwnerTraceInteractionNext),(uint64_t)CJGUI_OWNER_TRACE_INTERACTION_CAPACITY),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionDropped),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionSourceMissing),
        (unsigned long long)atomic_load(&gCjguiOwnerTraceInteractionWorkNs));
    uint64_t startupCount = atomic_load_explicit(&gCjguiOwnerTraceStartupCount, memory_order_acquire);
    if (startupCount > CJGUI_OWNER_TRACE_STARTUP_CAPACITY) startupCount = CJGUI_OWNER_TRACE_STARTUP_CAPACITY;
    uint64_t activityNext = atomic_load_explicit(&gCjguiOwnerTraceActivityNext, memory_order_acquire);
    uint64_t activityFirstOrdinal = activityNext > CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY ?
        activityNext - CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY : 0;
    uint64_t criticalNext = atomic_load_explicit(&gCjguiOwnerTraceCriticalNext, memory_order_acquire);
    uint64_t criticalFirstOrdinal = criticalNext > CJGUI_OWNER_TRACE_CRITICAL_CAPACITY ?
        criticalNext - CJGUI_OWNER_TRACE_CRITICAL_CAPACITY : 0;
    CjguiOwnerTraceExportRetainedRecords(first, slowFirst, slowLast, startupCount,
        activityFirstOrdinal, activityNext, criticalFirstOrdinal, criticalNext);
    if (slowLast > 0 && slowFirst > 0) {
        uint64_t slowEnd = slowLast < slowBeforeRingEnd ? slowLast : slowBeforeRingEnd;
        for (uint64_t sequence = slowFirst; sequence <= slowEnd; sequence++) {
            CjguiOwnerTraceRecord *slot = &gCjguiOwnerTraceSlowRecords[
                (sequence - 1) % CJGUI_OWNER_TRACE_SLOW_CAPACITY];
            bool expected = false;
            if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
                    memory_order_acquire, memory_order_relaxed)) continue;
            if (atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == sequence)
                CjguiOwnerTraceWriteRecord(slot);
            atomic_store_explicit(&slot->writing, false, memory_order_release);
        }
    }
    for (uint64_t sequence = first; sequence <= last; sequence++) {
        CjguiOwnerTraceRecord *slot = &gCjguiOwnerTraceRecords[(sequence - 1) % CJGUI_OWNER_TRACE_CAPACITY];
        bool expected = false;
        if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
                memory_order_acquire, memory_order_relaxed)) continue;
        if (atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == sequence) {
            CjguiOwnerTraceWriteRecord(slot);
        }
        atomic_store_explicit(&slot->writing, false, memory_order_release);
    }
    uint64_t sampleLast = atomic_load_explicit(&gCjguiOwnerTraceSampleSequence, memory_order_acquire);
    uint64_t sampleFirst = sampleLast > CJGUI_OWNER_TRACE_SAMPLE_CAPACITY ?
        sampleLast - CJGUI_OWNER_TRACE_SAMPLE_CAPACITY + 1 : (sampleLast ? 1 : 0);
    uint64_t slowSampleFirst = atomic_load_explicit(&gCjguiOwnerTraceSlowSampleFirst, memory_order_acquire);
    uint64_t slowSampleLast = atomic_load_explicit(&gCjguiOwnerTraceSlowSampleLast, memory_order_acquire);
    if (slowSampleFirst > 0 && slowSampleLast >= slowSampleFirst) {
        for (uint64_t sequence = slowSampleFirst; sequence <= slowSampleLast; sequence++) {
            CjguiOwnerTraceStackSample *slot = &gCjguiOwnerTraceSlowStackSamples[
                (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
            bool expected = false;
            if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
                    memory_order_acquire, memory_order_relaxed)) continue;
            if (atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == sequence)
                CjguiOwnerTraceWriteStackSample(slot);
            atomic_store_explicit(&slot->writing, false, memory_order_release);
        }
    }
    for (uint64_t sequence = sampleFirst; sequence > 0 && sequence <= sampleLast; sequence++) {
        CjguiOwnerTraceStackSample *slot = &gCjguiOwnerTraceStackSamples[
            (sequence - 1) % CJGUI_OWNER_TRACE_SAMPLE_CAPACITY];
        bool expected = false;
        if (!atomic_compare_exchange_strong_explicit(&slot->writing, &expected, true,
                memory_order_acquire, memory_order_relaxed)) continue;
        if (atomic_load_explicit(&slot->publishedSequence, memory_order_acquire) == sequence &&
            !CjguiOwnerTraceSlowSampleHasSequence(sequence))
            CjguiOwnerTraceWriteStackSample(slot);
        atomic_store_explicit(&slot->writing, false, memory_order_release);
    }
    fflush(stderr);
    uint64_t afterRows = CjguiOwnerTraceNanoseconds();
    uint64_t exportNs = afterRows >= exportStarted ? afterRows - exportStarted : 0;
    uint64_t firstNs = atomic_load_explicit(&gCjguiOwnerTraceFirstNs, memory_order_relaxed);
    uint64_t overwritten = last > CJGUI_OWNER_TRACE_CAPACITY ? last - CJGUI_OWNER_TRACE_CAPACITY : 0;
    uint64_t dropped = atomic_load_explicit(&gCjguiOwnerTraceDropped, memory_order_relaxed);
    uint64_t slowTurn = atomic_load_explicit(&gCjguiOwnerTraceSlowTurn, memory_order_relaxed);
    uint64_t slowDropped = atomic_load_explicit(&gCjguiOwnerTraceSlowDropped, memory_order_relaxed);
    uint64_t sampleDropped = atomic_load_explicit(&gCjguiOwnerTraceSampleDropped, memory_order_relaxed);
    uint64_t sampleOverwritten = atomic_load_explicit(&gCjguiOwnerTraceSampleOverwritten, memory_order_relaxed);
    uint64_t slowSampleCount = atomic_load_explicit(&gCjguiOwnerTraceSlowSampleCount, memory_order_relaxed);
    uint64_t slowSampleDropped = atomic_load_explicit(&gCjguiOwnerTraceSlowSampleDropped, memory_order_relaxed);
    uint64_t slowCaptureStarted = atomic_load_explicit(&gCjguiOwnerTraceSlowCaptureStartedNs, memory_order_relaxed);
    uint64_t slowCaptureFinished = atomic_load_explicit(&gCjguiOwnerTraceSlowCaptureFinishedNs, memory_order_relaxed);
    uint64_t slowCaptureCost = atomic_load_explicit(&gCjguiOwnerTraceSlowCaptureCostNs, memory_order_relaxed);
    uint64_t samplePauseNs = atomic_load_explicit(&gCjguiOwnerTraceSamplePauseNs, memory_order_relaxed);
    uint64_t samplePauseUnknown = atomic_load_explicit(&gCjguiOwnerTraceSamplePauseUnknown, memory_order_relaxed);
    uint64_t watchDropped = atomic_load_explicit(&gCjguiOwnerTraceWatchDropped, memory_order_relaxed);
    uint64_t criticalFirst = atomic_load_explicit(&gCjguiOwnerTraceCriticalFirstSequence, memory_order_relaxed);
    uint64_t criticalLast = atomic_load_explicit(&gCjguiOwnerTraceCriticalLastSequence, memory_order_relaxed);
    uint64_t criticalOverwritten = atomic_load_explicit(&gCjguiOwnerTraceCriticalOverwritten, memory_order_relaxed);
    uint64_t criticalDropped = atomic_load_explicit(&gCjguiOwnerTraceCriticalDropped, memory_order_relaxed);
    uint64_t startupStored = atomic_load_explicit(&gCjguiOwnerTraceStartupCount, memory_order_relaxed);
    if (startupStored > CJGUI_OWNER_TRACE_STARTUP_CAPACITY) startupStored = CJGUI_OWNER_TRACE_STARTUP_CAPACITY;
    uint64_t startupFirstSummary = atomic_load_explicit(&gCjguiOwnerTraceStartupFirstSequence, memory_order_relaxed);
    uint64_t startupLastSummary = atomic_load_explicit(&gCjguiOwnerTraceStartupLastSequence, memory_order_relaxed);
    uint64_t startupDropped = atomic_load_explicit(&gCjguiOwnerTraceStartupDropped, memory_order_relaxed);
    uint8_t startupState = atomic_load_explicit(&gCjguiOwnerTraceStartupState, memory_order_relaxed);
    uint64_t activityFirst = atomic_load_explicit(&gCjguiOwnerTraceActivityFirstSequence, memory_order_relaxed);
    uint64_t activityLast = atomic_load_explicit(&gCjguiOwnerTraceActivityLastSequence, memory_order_relaxed);
    uint64_t activityOverwritten = atomic_load_explicit(&gCjguiOwnerTraceActivityOverwritten, memory_order_relaxed);
    uint64_t activityDropped = atomic_load_explicit(&gCjguiOwnerTraceActivityDropped, memory_order_relaxed);
    uint64_t activityCaptureCount = atomic_load_explicit(&gCjguiOwnerTraceActivityCaptureCount, memory_order_relaxed);
    uint64_t activityCopyNs = atomic_load_explicit(&gCjguiOwnerTraceActivityCopyNs, memory_order_relaxed);
    uint64_t activitySourceMissing = atomic_load_explicit(&gCjguiOwnerTraceActivitySourceMissing, memory_order_relaxed);
    uint64_t summaryStarted = CjguiOwnerTraceNanoseconds();
    fprintf(stderr, "CJGUI_OWNER_TRACE v=1 kind=summary capacity=%u first_seq=%llu last_seq=%llu overwritten=%llu dropped=%llu export_ns=%llu process_wall_ns=%llu slow_capacity=%u slow_turn=%s slow_first_seq=%llu slow_last_seq=%llu slow_dropped=%llu slow_capture_started_ns=%s slow_capture_finished_ns=%s slow_capture_cost_ns=%s critical_capacity=%u critical_first_seq=%llu critical_last_seq=%llu critical_overwritten=%llu critical_dropped=%llu startup_capacity=%u startup_state=%u startup_first_seq=%llu startup_last_seq=%llu startup_records=%llu startup_dropped=%llu activity_capacity=%u activity_first_seq=%llu activity_last_seq=%llu activity_overwritten=%llu activity_dropped=%llu activity_capture_count=%llu activity_copy_ns=%llu activity_source_missing=%llu stack_sample_capacity=%u stack_sample_first=%llu stack_sample_last=%llu stack_sample_overwritten=%llu stack_sample_dropped=%llu slow_sample_first=%llu slow_sample_last=%llu slow_sample_count=%llu slow_sample_dropped=%llu stack_sample_pause_ns=%llu stack_sample_pause_unknown=%llu stack_watch_dropped=%llu stack_samples_enabled=%u atexit_registered=%u\n",
        CJGUI_OWNER_TRACE_CAPACITY, (unsigned long long)first, (unsigned long long)last,
        (unsigned long long)overwritten, (unsigned long long)dropped,
        (unsigned long long)exportNs,
        afterRows >= firstNs && firstNs ? (unsigned long long)(afterRows - firstNs) : 0ULL,
        CJGUI_OWNER_TRACE_SLOW_CAPACITY,
        slowTurn == UINT64_MAX ? "unknown" : CjguiOwnerTraceId(slowTurn, (char[32]){0}),
        (unsigned long long)slowFirst, (unsigned long long)slowLast, (unsigned long long)slowDropped,
        CjguiOwnerTraceId(slowCaptureStarted, (char[32]){0}),
        CjguiOwnerTraceId(slowCaptureFinished, (char[32]){0}),
        CjguiOwnerTraceId(slowCaptureCost, (char[32]){0}),
        CJGUI_OWNER_TRACE_CRITICAL_CAPACITY, (unsigned long long)criticalFirst,
        (unsigned long long)criticalLast, (unsigned long long)criticalOverwritten,
        (unsigned long long)criticalDropped, CJGUI_OWNER_TRACE_STARTUP_CAPACITY, startupState,
        (unsigned long long)startupFirstSummary, (unsigned long long)startupLastSummary,
        (unsigned long long)startupStored, (unsigned long long)startupDropped,
        CJGUI_OWNER_TRACE_ACTIVITY_CAPACITY, (unsigned long long)activityFirst,
        (unsigned long long)activityLast, (unsigned long long)activityOverwritten,
        (unsigned long long)activityDropped, (unsigned long long)activityCaptureCount,
        (unsigned long long)activityCopyNs, (unsigned long long)activitySourceMissing,
        CJGUI_OWNER_TRACE_SAMPLE_CAPACITY, (unsigned long long)sampleFirst,
        (unsigned long long)sampleLast, (unsigned long long)sampleOverwritten,
        (unsigned long long)sampleDropped,
        (unsigned long long)slowSampleFirst, (unsigned long long)slowSampleLast,
        (unsigned long long)slowSampleCount, (unsigned long long)slowSampleDropped,
        (unsigned long long)samplePauseNs,
        (unsigned long long)samplePauseUnknown,
        (unsigned long long)watchDropped, CjguiOwnerTraceThreadSamplesEnabled(),
        atomic_load_explicit(&gCjguiOwnerTraceExitHandlerRegistered, memory_order_acquire));
    fflush(stderr);
    uint64_t afterSummary = CjguiOwnerTraceNanoseconds();
    uint64_t measuredExportNs = afterSummary >= exportStarted ? afterSummary - exportStarted : 0;
    uint64_t measuredProcessWallNs = afterSummary >= firstNs && firstNs ? afterSummary - firstNs : 0;
    uint64_t summaryWriteFlushNs = afterSummary >= summaryStarted ? afterSummary - summaryStarted : 0;
    fprintf(stderr, "CJGUI_OWNER_TRACE v=1 kind=export stage=end export_ns=%llu process_wall_ns=%llu summary_write_flush_ns=%llu final_footer_flush_included=0 export_scope=%s resume_unresolved=%llu\n",
        (unsigned long long)measuredExportNs, (unsigned long long)measuredProcessWallNs,
        (unsigned long long)summaryWriteFlushNs,
        atomic_load(&gCjguiOwnerTraceFinalExport) ? "final" : "snapshot",
        (unsigned long long)atomic_load(&gCjguiOwnerTraceResumeUnresolved));
    int flushed = fflush(stderr);
    BOOL complete = flushed == 0 && !ferror(stderr) && !atomic_load(&gCjguiOwnerTraceResumeUnresolved);
    if (!complete) {
        const char failure[] = "CJGUI_OWNER_TRACE_EXPORT_FAILED reason=write_flush_or_unresolved_resume\n";
        (void)write(STDERR_FILENO, failure, sizeof(failure) - 1);
    }
    pthread_mutex_lock(&gCjguiOwnerTraceExportLock);
    atomic_store(&gCjguiOwnerTraceExportState, complete ? 2 : 3);
    pthread_cond_broadcast(&gCjguiOwnerTraceExportCondition);
    pthread_mutex_unlock(&gCjguiOwnerTraceExportLock);
}

uint8_t cjgui_internal_renderer_finalize_owner_trace(void) {
    CjguiOwnerTraceStopSampler();
    // The application cleanup ticket is still held here. Export the same
    // completed outer rounds before AppKit may terminate the process; atexit
    // remains an idempotent fallback for clients without this entry scope.
    CjguiOwnerTurnCostExport();
    BOOL costComplete=!CjguiOwnerTurnCostEnabled() || gCjguiOwnerTurnCostExportSucceeded;
    if (!CjguiOwnerPhaseTraceEnabled() && !atomic_load(&gCjguiOwnerTraceEnabledObserved)) return costComplete?2:3;
    if (!atomic_load(&gCjguiOwnerTraceExportStarted)) atomic_store(&gCjguiOwnerTraceFinalExport, true);
    cjgui_internal_renderer_owner_trace_export();
    pthread_mutex_lock(&gCjguiOwnerTraceExportLock);
    while (atomic_load(&gCjguiOwnerTraceExportState) <= 1) {
        if (atomic_load(&gCjguiOwnerTraceExportState) == 1 &&
            pthread_equal(pthread_self(), gCjguiOwnerTraceExportThread)) {
            pthread_mutex_unlock(&gCjguiOwnerTraceExportLock);
            return 3; // reentrant finalizer cannot claim the exporter is done
        }
        pthread_cond_wait(&gCjguiOwnerTraceExportCondition, &gCjguiOwnerTraceExportLock);
    }
    uint8_t state = atomic_load(&gCjguiOwnerTraceExportState);
    BOOL final = atomic_load(&gCjguiOwnerTraceFinalExport);
    pthread_mutex_unlock(&gCjguiOwnerTraceExportLock);
    if (!final && state == 2) {
        // The running snapshot is complete, but it is not the cleanup
        // terminal. Publish that failure before a cleanup ticket can read
        // the terminal; otherwise it would report the old snapshot's done.
        pthread_mutex_lock(&gCjguiOwnerTraceExportLock);
        atomic_store(&gCjguiOwnerTraceExportState, 3);
        pthread_cond_broadcast(&gCjguiOwnerTraceExportCondition);
        pthread_mutex_unlock(&gCjguiOwnerTraceExportLock);
        const char failure[] = "CJGUI_OWNER_TRACE_EXPORT_FAILED reason=prior_running_snapshot_not_final\n";
        (void)write(STDERR_FILENO, failure, sizeof(failure) - 1);
        return 3;
    }
    return state == 2 && costComplete ? 2 : 3;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceOwnerPhase(uint64_t session, const char *name, uint64_t started) {
    if (!started) return;
    uint64_t turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    uint32_t phase = CJGUI_OWNER_PHASE_UNKNOWN;
    if (name && strstr(name, "pump.before_idle")) phase = CJGUI_OWNER_PHASE_PUMP_BEFORE_IDLE;
    else if (name && strstr(name, "pump.after_idle")) phase = CJGUI_OWNER_PHASE_PUMP_AFTER_IDLE;
    else if (name && strstr(name, "focus.prepare_inactive_text")) phase = CJGUI_OWNER_PHASE_FOCUS_INACTIVE_TEXT;
    else if (name && strstr(name, "focus.proxy_properties.container_flags")) phase = CJGUI_OWNER_PHASE_FOCUS_PROXY_FLAGS;
    else if (name && strstr(name, "focus.proxy_properties.color")) phase = CJGUI_OWNER_PHASE_FOCUS_PROXY_COLOR;
    else if (name && strstr(name, "focus.proxy_properties.body")) phase = CJGUI_OWNER_PHASE_FOCUS_PROXY_BODY;
    else if (name && strstr(name, "focus.proxy_properties.selection")) phase = CJGUI_OWNER_PHASE_FOCUS_PROXY_SELECTION;
    else if (name && strstr(name, "focus.position_input_proxy")) phase = CJGUI_OWNER_PHASE_FOCUS_PROXY_POSITION;
    else if (name && (strstr(name, "focus.input_first_responder") || strstr(name, "focus.non_text_first_responder"))) phase = CJGUI_OWNER_PHASE_FOCUS_FIRST_RESPONDER;
    else if (name && strstr(name, "focus.command_menu")) phase = CJGUI_OWNER_PHASE_FOCUS_COMMAND_MENU;
    else if (name && (strstr(name, "focus.accessibility") || strstr(name, "focus.non_text_accessibility"))) phase = CJGUI_OWNER_PHASE_FOCUS_ACCESSIBILITY;
    else if (name && strstr(name, "focus.refresh_gpu_text")) phase = CJGUI_OWNER_PHASE_FOCUS_GPU_TEXT;
    else if (name && strstr(name, "focus.caret_display_tail")) phase = CJGUI_OWNER_PHASE_FOCUS_CARET_DISPLAY;
    else if (name && strstr(name, "focus_node.")) phase = CJGUI_OWNER_PHASE_FOCUS_TOTAL;
    else if (name && strstr(name, "focus_composable_node.")) phase = CJGUI_OWNER_PHASE_NATIVE_FOCUS_NODE;
    else if (name && strstr(name, "restore_composable_selection.")) phase = CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION;
    else if (name && strstr(name, "projection.input_admission")) phase = CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION;
    else if (name && (strstr(name, "projection.refresh_gpu_text") || strstr(name, "refresh_gpu_text_for_active_input"))) phase = CJGUI_OWNER_PHASE_ACTIVE_GPU_TEXT;
    uint64_t span = CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_PHASE_BEGIN, session, turn, 0,
        0, 0, phase, 0, started, 0);
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, turn, 0,
        0, 0, phase, span);
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceOwnerIdleWait(uint64_t session, uint64_t started, uint64_t ended) {
    if (!started || ended < started) return;
    if (!CjguiOwnerPhaseTraceEnabled()) return;
    atomic_fetch_add_explicit(&gCjguiOwnerTraceCurrentTurnIdleNs, ended - started, memory_order_relaxed);
    uint64_t turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    uint64_t threadId = 0;
    if (pthread_threadid_np(NULL, &threadId) != 0 || threadId == 0) threadId = UINT64_MAX;
    uint64_t span = CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_IDLE_BEGIN, session, turn, 0,
        0, 0, CJGUI_OWNER_PHASE_IDLE_WAIT, 0, started, threadId);
    CjguiOwnerTraceAppendAt(CJGUI_OWNER_TRACE_IDLE_END, session, turn, 0,
        0, 0, CJGUI_OWNER_PHASE_IDLE_WAIT, span, ended, threadId);
}


CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerWaitTraceEnabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        const char *value = getenv("CJGUI_OWNER_WAIT_TRACE");
        enabled = value && strcmp(value, "1") == 0 ? 1 : 0;
    }
    return enabled != 0;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceEmit(uint32_t phase, uint64_t waitId, uint32_t auxiliary,
    uint64_t value, uint64_t monoNs, uint64_t session, uint64_t turn, uint64_t generation,
    uint64_t threadId) {
    if (!CjguiOwnerWaitTraceEnabled()) return;
    (void)CjguiOwnerTraceAppendAtWithOwnerIdentity(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        session, turn, waitId, auxiliary, generation, phase, value, monoNs, threadId,
        0, 0, NO, UINT64_MAX);
}

static void CjguiOwnerWaitTraceCurrentContext(uint64_t *outSession, uint64_t *outTurn,
    uint64_t *outGeneration) {
    uint64_t turn = atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
    uint64_t startedTurn = atomic_load_explicit(&gCjguiOwnerTraceTurnStartIdentity, memory_order_acquire);
    uint64_t session = atomic_load_explicit(&gCjguiOwnerTraceTurnStartSession, memory_order_acquire);
    uint64_t generation = atomic_load_explicit(&gCjguiOwnerTraceTurnStartGeneration, memory_order_acquire);
    if (!turn || turn == UINT64_MAX || turn != startedTurn) {
        turn = UINT64_MAX;
        session = 0;
        generation = UINT64_MAX;
    }
    *outSession = session;
    *outTurn = turn;
    *outGeneration = generation;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiOwnerWaitNotifyFact CjguiOwnerWaitTraceNotification(
    uint32_t category, uint64_t sourceSession) {
    CjguiOwnerWaitNotifyFact fact = {0};
    if (CjguiOwnerWaitTraceEnabled()) {
        fact.waitId = atomic_load_explicit(&gCjguiOwnerWaitTraceActiveId, memory_order_acquire);
        if (fact.waitId && fact.waitId != UINT64_MAX) {
            fact.ownerSession = atomic_load_explicit(&gCjguiOwnerWaitTraceActiveSession, memory_order_relaxed);
            fact.ownerTurn = atomic_load_explicit(&gCjguiOwnerWaitTraceActiveTurn, memory_order_relaxed);
            fact.ownerGeneration = atomic_load_explicit(&gCjguiOwnerWaitTraceActiveGeneration, memory_order_relaxed);
        } else {
            fact.waitId = 0;
            fact.ownerTurn = UINT64_MAX;
            fact.ownerGeneration = UINT64_MAX;
        }
        fact.sourceSession = sourceSession;
        fact.category = category;
    }
    return fact;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceEmitNotify(const CjguiOwnerWaitNotifyFact *fact, uint64_t sessionCapacity) {
    if (!fact || !CjguiOwnerWaitTraceEnabled() || !fact->monoNs) return;
    uint64_t threadId = UINT64_MAX;
    if (pthread_threadid_np(NULL, &threadId) != 0 || !threadId) threadId = UINT64_MAX;
    uint32_t phase = fact->category == CjguiOwnerWaitNotifyTicketWork
        ? CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_TICKET_REVISION
        : (fact->category == CjguiOwnerWaitNotifyGlobalWork
            ? CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_GLOBAL_REVISION
            : (fact->category == CjguiOwnerWaitNotifyReadyEvent
                ? CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_READY_REVISION
                : CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_REFRESH_DEMAND_REVISION));
    uint32_t sourceSession = fact->sourceSession <= sessionCapacity
        ? (uint32_t)fact->sourceSession : 0;
    CjguiOwnerWaitTraceEmit(phase, fact->waitId, sourceSession, fact->revision,
        fact->monoNs, fact->ownerSession, fact->ownerTurn, fact->ownerGeneration, threadId);
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerWaitTraceBegin(uint64_t absoluteDeadlineNs,
    uint64_t effectiveDeadlineNs, uint64_t observedRevision, uint64_t entryMonoNs,
    uint64_t *outSession, uint64_t *outTurn, uint64_t *outGeneration, uint64_t *outThreadId,
    BOOL *outTracked) {
    if (!CjguiOwnerWaitTraceEnabled()) return 0;
    uint64_t waitId = atomic_fetch_add_explicit(&gCjguiOwnerWaitTraceNextId, 1,
        memory_order_relaxed) + 1;
    CjguiOwnerWaitTraceCurrentContext(outSession, outTurn, outGeneration);
    *outThreadId = UINT64_MAX;
    if (pthread_threadid_np(NULL, outThreadId) != 0 || !*outThreadId) *outThreadId = UINT64_MAX;
    uint64_t expected = 0;
    BOOL tracked = atomic_compare_exchange_strong_explicit(&gCjguiOwnerWaitTraceActiveId,
        &expected, UINT64_MAX, memory_order_acq_rel, memory_order_relaxed);
    if (tracked) {
        atomic_store_explicit(&gCjguiOwnerWaitTraceActiveSession, *outSession, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerWaitTraceActiveTurn, *outTurn, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerWaitTraceActiveGeneration, *outGeneration, memory_order_relaxed);
        atomic_store_explicit(&gCjguiOwnerWaitTraceActiveId, waitId, memory_order_release);
    }
    if (outTracked) *outTracked = tracked;
    CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_ABSOLUTE_DEADLINE, waitId, 0,
        absoluteDeadlineNs, entryMonoNs, *outSession, *outTurn, *outGeneration, *outThreadId);
    CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_EFFECTIVE_DEADLINE, waitId, 0,
        effectiveDeadlineNs, entryMonoNs, *outSession, *outTurn, *outGeneration, *outThreadId);
    CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_OBSERVED_REVISION, waitId, 0,
        observedRevision, entryMonoNs, *outSession, *outTurn, *outGeneration, *outThreadId);
    return waitId;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceFinish(uint64_t waitId, BOOL tracked, uint32_t reason,
    int32_t nativeStatus, uint64_t currentRevision, uint64_t exitMonoNs,
    uint64_t session, uint64_t turn, uint64_t generation, uint64_t threadId) {
    if (!waitId) return;
    uint32_t phase = reason == CjguiOwnerWaitExitRevisionChanged
        ? CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_REVISION_CHANGED
        : (reason == CjguiOwnerWaitExitReadyEvent
            ? CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_READY_EVENT
            : (reason == CjguiOwnerWaitExitDeadline
                ? CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_DEADLINE
                : (reason == CjguiOwnerWaitExitMainThread
                    ? CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_MAIN_THREAD
                    : CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_ERROR)));
    CjguiOwnerWaitTraceEmit(phase, waitId, (uint64_t)(int64_t)nativeStatus,
        currentRevision, exitMonoNs, session, turn, generation, threadId);
    if (tracked) {
        uint64_t expected = waitId;
        (void)atomic_compare_exchange_strong_explicit(&gCjguiOwnerWaitTraceActiveId,
            &expected, 0, memory_order_acq_rel, memory_order_relaxed);
    }
}


CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceCurrentTurn(void) {
    return atomic_load_explicit(&gCjguiOwnerTraceCurrentTurn, memory_order_acquire);
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceCurrentTurnSequential(void) {
    return atomic_load(&gCjguiOwnerTraceCurrentTurn);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerTraceWasObserved(void) {
    return atomic_load_explicit(&gCjguiOwnerTraceEnabledObserved, memory_order_acquire);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerTraceMayCompleteCleanup(void) {
    return !atomic_load(&gCjguiOwnerTraceEnabledObserved) || atomic_load(&gCjguiOwnerTraceExportState) >= 2;
}

CJGUI_MACOS_NATIVE_PRIVATE uint8_t CjguiOwnerTraceExportState(void) {
    return atomic_load(&gCjguiOwnerTraceExportState);
}
