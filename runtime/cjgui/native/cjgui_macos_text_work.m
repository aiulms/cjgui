#import "cjgui_macos_text_work.h"
#import "cjgui_macos_owner_trace.h"
#include <pthread.h>

@implementation CjguiTextPreparationWorkerInput
@end

@interface CjguiTextPreparationWorkerJob ()
@property(nonatomic, assign) uint64_t generation;
@property(nonatomic, assign) uint64_t reservedBytes;
@property(nonatomic, assign) NSUInteger slotIndex;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *input;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiTextRasterSourceCredential *sourceCredential;
@property(nonatomic, assign) NSRect coverage;
@property(nonatomic, copy) NSArray<NSValue *> *tiles;
@property(nonatomic, assign) NSSize measuredExtent;
@property(nonatomic, assign) uint64_t plannedBytes;
@property(nonatomic, assign) uint64_t workerStartedMicros;
@property(nonatomic, assign) uint64_t workerCompletedMicros;
// Diagnostic identity is copied at the actual B submission, never guessed
// from whichever candidate happens to be current when its worker completes.
@property(nonatomic, assign) uint64_t traceTransferId;
@property(nonatomic, assign) uint64_t traceOwnerTurn;
@property(nonatomic, assign) CjguiTextPreparationWorkerState state;
@property(nonatomic, assign) BOOL workerLive;
@property(nonatomic, assign) BOOL consumerLive;
@property(nonatomic, assign) BOOL cancelled;
@property(nonatomic, copy) NSString *failure;
@end

@implementation CjguiTextPreparationWorkerJob
@end

@interface CjguiTextWorkReservation ()
@property(nonatomic, strong) CjguiTextPreparationWorkerJob *job;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *pendingInput;
@property(nonatomic) uint64_t pendingBytes;
@property(nonatomic) uint64_t waitingTicket;
@property(nonatomic) uint64_t reservedBytes;
@property(nonatomic) uint64_t sessionToken;
@property(nonatomic) uint64_t sessionGeneration;
@property(nonatomic) uint64_t preparationId;
@end

@implementation CjguiTextWorkReservation
- (instancetype)initWithSession:(uint64_t)token generation:(uint64_t)generation
                    preparation:(uint64_t)preparation {
    self = [super init];
    if (self) {
        _sessionToken = token;
        _sessionGeneration = generation;
        _preparationId = preparation;
    }
    return self;
}
@end

static pthread_mutex_t gCjguiTextPreparationWorkerLock = PTHREAD_MUTEX_INITIALIZER;
static __strong CjguiTextPreparationWorkerJob *gCjguiTextPreparationWorkerSlots[
    CjguiTextPreparationWorkerSlotCount];
typedef struct {
    uint64_t sessionToken;
    uint64_t sessionGeneration;
    uint64_t preparationId;
    uint64_t ticket;
    uint64_t reservedBytes;
} CjguiTextPreparationWaiter;
static CjguiTextPreparationWaiter gCjguiTextPreparationWaiters[
    CjguiTextPreparationWorkerWaiterCapacity];
static NSUInteger gCjguiTextPreparationWaiterCount = 0;
static uint64_t gCjguiTextPreparationNextTicket = 1;
static uint64_t gCjguiTextPreparationNextGeneration = 1;
static uint64_t gCjguiTextPreparationReservedBytes = 0;
static dispatch_queue_t gCjguiTextPreparationQueue;
static dispatch_once_t gCjguiTextPreparationQueueOnce;
#ifdef CJGUI_INTERNAL_TESTING
static pthread_cond_t gCjguiTextPreparationTestGateCondition = PTHREAD_COND_INITIALIZER;
static BOOL gCjguiTextPreparationTestGateClosed = NO;
static BOOL gCjguiTextPreparationTestWorkerAtGate = NO;
static BOOL gCjguiTextPreparationTestPublicationGateClosed = NO;
static BOOL gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
static __weak CjguiPreparedTextNodeLayout *gCjguiTextPreparationTestWeakSourceLayout;
static __weak CjguiPreparedTextNodeLayout *gCjguiTextPreparationTestWeakPainter;
static BOOL gCjguiTextPreparationTestDiscardedGraphsReleased = NO;
static uint64_t gCjguiTextPreparationTestJobsStarted = 0;
static uint64_t gCjguiTextPreparationTestJobsCompleted = 0;
#endif

static dispatch_queue_t CjguiTextPreparationWorkerQueue(void) {
    dispatch_once(&gCjguiTextPreparationQueueOnce, ^{
        dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_USER_INITIATED, 0);
        gCjguiTextPreparationQueue = dispatch_queue_create(
            "org.cjgui.composable-text-preparation", attributes);
    });
    return gCjguiTextPreparationQueue;
}

void cjgui_internal_renderer_owner_notify_work(void);
// Capacity is published under the existing text-worker lock. Notify only
// after releasing it, without capturing any job/preparation/native object.
static void CjguiTextPreparationNotifyCapacityAfterUnlock(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ cjgui_internal_renderer_owner_notify_work(); });
}

static void CjguiTextPreparationRemoveWaiterLocked(CjguiTextWorkReservation *reservation) {
    if (!reservation || !reservation.waitingTicket) return;
    for (NSUInteger index = 0; index < gCjguiTextPreparationWaiterCount; index++) {
        CjguiTextPreparationWaiter waiter = gCjguiTextPreparationWaiters[index];
        if (waiter.sessionToken != reservation.sessionToken ||
            waiter.sessionGeneration != reservation.sessionGeneration ||
            waiter.preparationId != reservation.preparationId ||
            waiter.ticket != reservation.waitingTicket) continue;
        for (NSUInteger move = index + 1; move < gCjguiTextPreparationWaiterCount; move++)
            gCjguiTextPreparationWaiters[move - 1] = gCjguiTextPreparationWaiters[move];
        gCjguiTextPreparationWaiterCount--;
        memset(&gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount], 0,
               sizeof(gCjguiTextPreparationWaiters[0]));
        uint64_t charge = waiter.reservedBytes;
        if (charge <= gCjguiTextPreparationReservedBytes)
            gCjguiTextPreparationReservedBytes -= charge;
        else
            gCjguiTextPreparationReservedBytes = 0;
        CjguiTextPreparationNotifyCapacityAfterUnlock();
        break;
    }
    reservation.waitingTicket = 0;
    reservation.reservedBytes = 0;
}

static void CjguiTextPreparationReleaseSlotLocked(CjguiTextPreparationWorkerJob *job) {
    if (!job || job.workerLive || job.consumerLive || job.slotIndex >= CjguiTextPreparationWorkerSlotCount ||
        gCjguiTextPreparationWorkerSlots[job.slotIndex] != job) return;
    gCjguiTextPreparationWorkerSlots[job.slotIndex] = nil;
    if (job.reservedBytes <= gCjguiTextPreparationReservedBytes)
        gCjguiTextPreparationReservedBytes -= job.reservedBytes;
    else
        gCjguiTextPreparationReservedBytes = 0;
    job.reservedBytes = 0;
    job.input = nil;
    job.sourceLayout = nil;
    job.painter = nil;
    job.sourceCredential = nil;
    job.tiles = nil;
    CjguiTextPreparationNotifyCapacityAfterUnlock();
}

// Transfers the conservative two-graph reservation from a completed worker
// job to a detached B spare. The worker has exited and the spare owns both
// graphs before this is called; the byte charge remains globally accounted.
static uint64_t CjguiTextPreparationReleaseSlotKeepingChargeLocked(CjguiTextPreparationWorkerJob *job) {
    if (!job || job.workerLive || job.slotIndex >= CjguiTextPreparationWorkerSlotCount ||
        gCjguiTextPreparationWorkerSlots[job.slotIndex] != job) return 0;
    uint64_t charge = job.reservedBytes;
    gCjguiTextPreparationWorkerSlots[job.slotIndex] = nil;
    job.consumerLive = NO;
    job.reservedBytes = 0;
    job.input = nil;
    job.sourceLayout = nil;
    job.painter = nil;
    job.sourceCredential = nil;
    job.tiles = nil;
    CjguiTextPreparationNotifyCapacityAfterUnlock();
    return charge;
}

static NSUInteger CjguiTextPreparationAvailableSlotLocked(void) {
    for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
        if (!gCjguiTextPreparationWorkerSlots[index]) return index;
    return NSNotFound;
}

static CjguiTextPreparationWorkerJob *CjguiTextPreparationReserve(
    CjguiTextWorkReservation *reservation, uint64_t reservedBytes,
    CjguiTextPreparationAdmission *outAdmission) {
    if (outAdmission) *outAdmission = CjguiTextPreparationAdmissionNotAdmitted;
    if (!reservation || !outAdmission) return nil;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (!reservation.waitingTicket) {
        if (reservedBytes == 0 || reservedBytes > CjguiTextPreparationWorkerMaxBytesPerJob ||
            reservedBytes > CjguiTextPreparationWorkerMaxReservedBytes -
                MIN(gCjguiTextPreparationReservedBytes, (uint64_t)CjguiTextPreparationWorkerMaxReservedBytes)) {
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            return nil;
        }
        if (gCjguiTextPreparationWaiterCount >= CjguiTextPreparationWorkerWaiterCapacity) {
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            return nil;
        }
        uint64_t ticket = gCjguiTextPreparationNextTicket++;
        if (!ticket || !gCjguiTextPreparationNextTicket) {
            gCjguiTextPreparationNextTicket = 1;
            ticket = gCjguiTextPreparationNextTicket++;
        }
        reservation.waitingTicket = ticket;
        gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount++] =
            (CjguiTextPreparationWaiter){reservation.sessionToken, reservation.sessionGeneration,
                                         reservation.preparationId, ticket, reservedBytes};
        reservation.reservedBytes = reservedBytes;
        gCjguiTextPreparationReservedBytes += reservedBytes;
    }
    CjguiTextPreparationWaiter first = gCjguiTextPreparationWaiters[0];
    BOOL isHead = first.sessionToken == reservation.sessionToken &&
        first.sessionGeneration == reservation.sessionGeneration &&
        first.preparationId == reservation.preparationId &&
        first.ticket == reservation.waitingTicket;
    NSUInteger slotIndex = isHead ? CjguiTextPreparationAvailableSlotLocked() : NSNotFound;
    if (slotIndex == NSNotFound) {
        *outAdmission = CjguiTextPreparationAdmissionWaiting;
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return nil;
    }
    CjguiTextPreparationWorkerJob *job = [CjguiTextPreparationWorkerJob new];
    job.generation = gCjguiTextPreparationNextGeneration++;
    if (!job.generation || !gCjguiTextPreparationNextGeneration) {
        gCjguiTextPreparationNextGeneration = 1;
        job.generation = gCjguiTextPreparationNextGeneration++;
    }
    job.slotIndex = slotIndex;
    job.reservedBytes = reservation.reservedBytes;
    job.state = CjguiTextPreparationWorkerStateQueued;
    job.consumerLive = YES;
    gCjguiTextPreparationWorkerSlots[slotIndex] = job;
    for (NSUInteger move = 1; move < gCjguiTextPreparationWaiterCount; move++)
        gCjguiTextPreparationWaiters[move - 1] = gCjguiTextPreparationWaiters[move];
    gCjguiTextPreparationWaiterCount--;
    memset(&gCjguiTextPreparationWaiters[gCjguiTextPreparationWaiterCount], 0,
           sizeof(gCjguiTextPreparationWaiters[0]));
    reservation.waitingTicket = 0;
    reservation.reservedBytes = 0;
    *outAdmission = CjguiTextPreparationAdmissionStarted;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return job;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiSelectionBWorkerTrace(CjguiTextPreparationWorkerJob *job,
    CjguiTextPreparationWorkerInput *input, uint32_t kind, uint32_t phase, uint64_t span) {
    if (!CjguiOwnerPhaseTraceEnabled() || !job || !input) return 0;
    if (kind == CJGUI_OWNER_TRACE_PHASE_END && !span) return 0;
    // `dispatch` here is this private worker's real reservation generation.
    // No view or mutable graph is read, no watch or formatted I/O is installed.
    return CjguiOwnerTraceAppend(kind, input.sessionToken, job.traceOwnerTurn,
        job.traceTransferId, job.generation, input.sessionGeneration, phase, span);
}

static void CjguiTextPreparationTestWorkerGate(void) {
#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (gCjguiTextPreparationTestGateClosed) {
        gCjguiTextPreparationTestWorkerAtGate = YES;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
        while (gCjguiTextPreparationTestGateClosed)
            pthread_cond_wait(&gCjguiTextPreparationTestGateCondition,
                              &gCjguiTextPreparationWorkerLock);
        gCjguiTextPreparationTestWorkerAtGate = NO;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
#endif
}

static void CjguiRunTextPreparationWorker(CjguiTextPreparationWorkerJob *job, CjguiTextWorkCompute compute) {
    CjguiTextPreparationTestWorkerGate();
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (!job || job.cancelled || !job.consumerLive) {
        if (job) {
            job.workerLive = NO;
            job.state = CjguiTextPreparationWorkerStateCancelled;
            CjguiTextPreparationReleaseSlotLocked(job);
        }
#ifdef CJGUI_INTERNAL_TESTING
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
#endif
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return;
    }
    job.state = CjguiTextPreparationWorkerStateRunning;
    job.workerStartedMicros = cjgui_internal_renderer_owner_clock_ns() / UINT64_C(1000);
#ifdef CJGUI_INTERNAL_TESTING
    if (gCjguiTextPreparationTestJobsStarted < UINT64_MAX) gCjguiTextPreparationTestJobsStarted++;
#endif
    CjguiTextPreparationWorkerInput *input = job.input;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);

    CjguiTextWorkResult result = {0};
    @autoreleasepool {
        compute(job, input, &result);
    }
    uint64_t workerCompletedMicros = cjgui_internal_renderer_owner_clock_ns() / UINT64_C(1000);

#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestWeakSourceLayout = result.source;
    gCjguiTextPreparationTestWeakPainter = result.painter;
    if (gCjguiTextPreparationTestPublicationGateClosed) {
        gCjguiTextPreparationTestWorkerAtPublicationGate = YES;
        pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
        while (gCjguiTextPreparationTestPublicationGateClosed)
            pthread_cond_wait(&gCjguiTextPreparationTestGateCondition,
                              &gCjguiTextPreparationWorkerLock);
        gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
#endif

    // Retain only the immutable input for the terminal diagnostic record.
    CjguiTextPreparationWorkerInput *traceInput = input;
    // The autorelease pool is gone. Keep the reservation charged until all
    // worker-local graph references have either moved into the job or dropped.
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
#ifdef CJGUI_INTERNAL_TESTING
    if (gCjguiTextPreparationTestJobsCompleted < UINT64_MAX) gCjguiTextPreparationTestJobsCompleted++;
#endif
    if (job.cancelled || !job.consumerLive) {
        job.state = CjguiTextPreparationWorkerStateCancelled;
        job.input = nil;
        job.sourceLayout = nil;
        job.painter = nil;
        job.sourceCredential = nil;
        job.tiles = nil;
        input = nil;
        result.source = nil;
        result.painter = nil;
        result.credential = nil;
        result.tiles = nil;
#ifdef CJGUI_INTERNAL_TESTING
        gCjguiTextPreparationTestDiscardedGraphsReleased =
            gCjguiTextPreparationTestWeakSourceLayout == nil &&
            gCjguiTextPreparationTestWeakPainter == nil;
#endif
        job.workerLive = NO;
        CjguiTextPreparationReleaseSlotLocked(job);
    } else if (![result.failure isEqualToString:@"none"]) {
        job.failure = result.failure;
        job.input = nil;
        input = nil;
        result.source = nil;
        result.painter = nil;
        result.credential = nil;
        result.tiles = nil;
        job.workerLive = NO;
        job.state = CjguiTextPreparationWorkerStateFailed;
    } else {
        job.sourceLayout = result.source;
        job.painter = result.painter;
        job.sourceCredential = result.credential;
        job.coverage = result.coverage;
        job.tiles = result.tiles;
        job.measuredExtent = result.extent;
        job.plannedBytes = result.plannedBytes;
        job.workerCompletedMicros = workerCompletedMicros;
        input = nil;
        result.source = nil;
        result.painter = nil;
        result.credential = nil;
        result.tiles = nil;
        job.workerLive = NO;
        job.state = CjguiTextPreparationWorkerStateReady;
    }
#ifdef CJGUI_INTERNAL_TESTING
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
#endif
    CjguiTextPreparationWorkerState terminalState = job.state;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    CjguiSelectionBWorkerTrace(job, traceInput, CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, 324,
        (uint64_t)terminalState);
    // Actual completion/failure, after graph publication and workerLive=false,
    // wakes the retained mailbox instead of requiring owner-side polling.
    cjgui_internal_renderer_owner_notify_work();
}

#ifdef CJGUI_INTERNAL_TESTING
static void CjguiTextPreparationTestCloseWorkerGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestGateClosed = YES;
    gCjguiTextPreparationTestWorkerAtGate = NO;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForWorkerGate(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    while (!gCjguiTextPreparationTestWorkerAtGate && result == 0)
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    BOOL reached = gCjguiTextPreparationTestWorkerAtGate;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return reached;
}
static void CjguiTextPreparationTestOpenWorkerGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestGateClosed = NO;
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForFinished(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    for (;;) {
        BOOL running = NO;
        for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
            running |= gCjguiTextPreparationWorkerSlots[index].workerLive;
        if (!running || result != 0) break;
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    }
    BOOL finished = YES;
    for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++)
        finished &= !gCjguiTextPreparationWorkerSlots[index].workerLive;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return finished;
}
// Narrow test-only exports for managed cancellation tests. Production builds
// omit these symbols and the gate itself remains inert unless explicitly
// closed by an internal test.
void cjgui_internal_renderer_test_close_text_preparation_worker_gate(void) {
    CjguiTextPreparationTestCloseWorkerGate();
}
int32_t cjgui_internal_renderer_test_wait_for_text_preparation_worker_gate(uint32_t timeoutMs) {
    return CjguiTextPreparationTestWaitForWorkerGate(timeoutMs) ? 1 : 0;
}
void cjgui_internal_renderer_test_open_text_preparation_worker_gate(void) {
    CjguiTextPreparationTestOpenWorkerGate();
}
int32_t cjgui_internal_renderer_test_wait_for_text_preparation_finished(uint32_t timeoutMs) {
    return CjguiTextPreparationTestWaitForFinished(timeoutMs) ? 1 : 0;
}
static void CjguiTextPreparationTestClosePublicationGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestPublicationGateClosed = YES;
    gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
    gCjguiTextPreparationTestWeakSourceLayout = nil;
    gCjguiTextPreparationTestWeakPainter = nil;
    gCjguiTextPreparationTestDiscardedGraphsReleased = NO;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
static BOOL CjguiTextPreparationTestWaitForPublicationGate(uint32_t timeoutMs) {
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += timeoutMs / 1000;
    deadline.tv_nsec += (long)(timeoutMs % 1000) * 1000000L;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    int result = 0;
    while (!gCjguiTextPreparationTestWorkerAtPublicationGate && result == 0)
        result = pthread_cond_timedwait(&gCjguiTextPreparationTestGateCondition,
            &gCjguiTextPreparationWorkerLock, &deadline);
    BOOL reached = gCjguiTextPreparationTestWorkerAtPublicationGate;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return reached;
}
static void CjguiTextPreparationTestOpenPublicationGate(void) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    gCjguiTextPreparationTestPublicationGateClosed = NO;
    pthread_cond_broadcast(&gCjguiTextPreparationTestGateCondition);
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
#endif

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkCancel(CjguiTextWorkReservation *reservation) {
    if (!reservation) return;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    CjguiTextPreparationRemoveWaiterLocked(reservation);
    reservation.pendingInput = nil;
    reservation.pendingBytes = 0;
    CjguiTextPreparationWorkerJob *job = reservation.job;
    if (job) {
        job.cancelled = YES;
        job.consumerLive = NO;
        if (!job.workerLive) {
            job.state = CjguiTextPreparationWorkerStateCancelled;
            CjguiTextPreparationReleaseSlotLocked(job);
            reservation.job = nil;
        }
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiTextPreparationAdmission CjguiTextWorkStart(
    CjguiTextWorkReservation *reservation, CjguiTextPreparationWorkerInput *input,
    uint64_t reservedBytes, uint64_t transferId, uint64_t ownerTurn, BOOL traceLaunch,
    CjguiTextWorkCompute compute) {
    CjguiTextPreparationAdmission admission = CjguiTextPreparationAdmissionNotAdmitted;
    CjguiTextPreparationWorkerJob *job = CjguiTextPreparationReserve(reservation, reservedBytes, &admission);
    if (!job) {
        if (admission == CjguiTextPreparationAdmissionWaiting) {
            reservation.pendingInput = input;
            reservation.pendingBytes = reservedBytes;
        }
        return admission;
    }
    CjguiTextWorkClearPendingInput(reservation);
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    job.input = input;
    job.workerLive = YES;
    job.traceTransferId = transferId;
    job.traceOwnerTurn = ownerTurn;
    reservation.job = job;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    if (traceLaunch) CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, 320, reservedBytes);
    dispatch_async(CjguiTextPreparationWorkerQueue(), ^{ CjguiRunTextPreparationWorker(job, compute); });
    return admission;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkClearPendingInput(CjguiTextWorkReservation *reservation) {
    reservation.pendingInput = nil;
    reservation.pendingBytes = 0;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiTextWorkFinish(CjguiTextWorkReservation *reservation,
    BOOL keepCharge) {
    uint64_t charge = 0;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    CjguiTextPreparationWorkerJob *job = reservation.job;
    if (job) {
        job.consumerLive = NO;
        if (keepCharge) charge = CjguiTextPreparationReleaseSlotKeepingChargeLocked(job);
        else CjguiTextPreparationReleaseSlotLocked(job);
        reservation.job = nil;
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return charge;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkReleaseDetachedCharge(uint64_t charge) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    if (charge <= gCjguiTextPreparationReservedBytes) gCjguiTextPreparationReservedBytes -= charge;
    else gCjguiTextPreparationReservedBytes = 0;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextWorkIsLive(CjguiTextPreparationWorkerJob *job) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    BOOL live = job.workerLive;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return live;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkTimes(CjguiTextPreparationWorkerJob *job,
    uint64_t *startedMicros, uint64_t *completedMicros) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    *startedMicros = job.workerStartedMicros;
    *completedMicros = job.workerCompletedMicros;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextWorkReadResult(CjguiTextPreparationWorkerJob *job,
    CjguiTextWorkResult *out) {
    if (!job || !out) return NO;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    CjguiTextPreparationWorkerState state = job.state;
    if (job.workerLive || state == CjguiTextPreparationWorkerStateQueued ||
        state == CjguiTextPreparationWorkerStateRunning) {
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
        return NO;
    }
    *out = (CjguiTextWorkResult){
        .state = state, .input = job.input, .source = job.sourceLayout, .painter = job.painter,
        .credential = job.sourceCredential, .coverage = job.coverage, .tiles = job.tiles,
        .extent = job.measuredExtent, .plannedBytes = job.plannedBytes, .failure = job.failure,
    };
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkVisitJobs(
    NS_NOESCAPE void (^visit)(CjguiTextPreparationWorkerJob *)) {
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    for (NSUInteger index = 0; index < CjguiTextPreparationWorkerSlotCount; index++) {
        CjguiTextPreparationWorkerJob *job = gCjguiTextPreparationWorkerSlots[index];
        if (job) visit(job);
    }
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
}
