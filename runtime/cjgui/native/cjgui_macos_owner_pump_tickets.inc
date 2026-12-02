// Bounded owner pump ticket state and wake publication.

typedef enum CjguiOwnerPumpTicketState {
    CjguiOwnerPumpTicketEmpty = 0,
    CjguiOwnerPumpTicketPending = 1,
    CjguiOwnerPumpTicketReady = 2,
} CjguiOwnerPumpTicketState;

// The owner and AppKit exchange one bounded POD result per session. The table
// is not an event queue: AppKit owns the actual per-session FIFO, while the
// ticket only holds the one event already removed from that FIFO.
typedef struct CjguiOwnerPumpTicket {
    CjguiOwnerPumpTicketState state;
    uint64_t session;
    uint64_t sessionGeneration;
    uint64_t nonce;
    // Changes only when same-generation private FIFO work is added/merged or
    // a legal predecessor terminal makes an existing head serviceable.
    uint64_t workRevision;
    uint64_t servicedWorkRevision;
    uint64_t traceTurn;
    uint64_t traceDispatch;
    uint32_t tracePhase;
    BOOL wantsEvent;
    BOOL canReuseEmptyProof;
    // Set only when the refresh gate observed this pending acquisition as
    // blocking a demanded refresh. The empty completion is then owner-visible
    // progress and advances the shared wait once; idle polls never set it.
    BOOL refreshDemandNoted;
    CjguiInternalRendererStatus status;
    CjguiInternalRendererEvent event;
    CjguiInternalInputTrace inputTrace;
    uint64_t pointerSessionGeneration;
    uint64_t pointerCoordinateEpoch;
    uint64_t pointerStreamSessionGeneration;
    uint64_t pointerStreamBindingEpoch;
    uint64_t pointerStreamFirstSequence;
    uint64_t pointerStreamLastSequence;
    uint64_t pointerStreamPreviousSequence;
    uint32_t pointerStreamPhase;
    uint64_t inputSessionGeneration;
    uint64_t inputSequence;
    uint64_t inputPreviousSequence;
    uint32_t inputEventKind;
    CjguiInternalRendererPointerEventGeometry pointerGeometry;
    CjguiMacPointerPresentationEvent pointerPresentation;
    CjguiInternalActivationPrefix activationPrefix;
    CjguiInternalCommandSource commandSource;
} CjguiOwnerPumpTicket;

static CjguiOwnerPumpTicket gCjguiOwnerPumpTickets[kCjguiSessionCapacity];
// A consumed NONE contains no payload. Retain only its generation-qualified
// fact, outside the one-event ticket, until real FIFO or retirement work arrives.
// All accesses use the existing ticket lock; no source/UI pointer is cached.
static uint64_t gCjguiOwnerPumpEmptyProofGeneration[kCjguiSessionCapacity];
static void CjguiOwnerPumpRememberEmptyLocked(NSUInteger index,CjguiOwnerPumpTicket *ticket) {
    gCjguiOwnerPumpEmptyProofGeneration[index]=
        ticket->status==CJGUI_INTERNAL_RENDERER_OK &&
        ticket->event.kind==CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
        ticket->wantsEvent && ticket->canReuseEmptyProof &&
        ticket->workRevision==ticket->servicedWorkRevision ? ticket->sessionGeneration : 0;
}

static pthread_mutex_t gCjguiOwnerPumpTicketLock = PTHREAD_MUTEX_INITIALIZER;
static CjguiInternalCommandSource gCjguiOwnerConsumedCommandSources[kCjguiSessionCapacity];
static uint64_t gCjguiCommandSourceOwnerThreads[kCjguiSessionCapacity];

static void CjguiPublishConsumedCommandSource(uint64_t session,CjguiInternalCommandSource source) {
    if (!session || session>kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    gCjguiOwnerConsumedCommandSources[session-1]=source;
    gCjguiCommandSourceOwnerThreads[session-1]=source.isValid ? CjguiCurrentNativeThreadId() : 0;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
}
static pthread_cond_t gCjguiOwnerPumpTicketCondition = PTHREAD_COND_INITIALIZER;
static uint64_t gCjguiOwnerPumpTicketNextNonce = 1;
static uint64_t gCjguiOwnerPumpGlobalWorkRevision = 1;
static _Thread_local BOOL gCjguiOwnerPumpServicingAsyncTicket = NO;
#ifdef CJGUI_OWNER_PUMP_TESTING
static _Atomic(bool) gCjguiOwnerPumpTestEnqueueBeforeReadyNonePublish = false;
static _Atomic(uint64_t) gCjguiOwnerPumpTestEnqueueSession = 0;
static _Atomic(uint32_t) gCjguiOwnerPumpTestEnqueueKind = 0;
static _Atomic(bool) gCjguiOwnerPumpTestEnqueueAfterEvent = false;
static _Atomic(uint64_t) gCjguiOwnerPumpTestAfterEventSession = 0;
static _Atomic(uint32_t) gCjguiOwnerPumpTestAfterEventKind = 0;
static _Atomic(uint64_t) gCjguiOwnerPumpTestPublishRaceNonce = 0;
static _Atomic(uint64_t) gCjguiOwnerPumpTestPublishRaceNextNonce = 0;
#endif

// The coordinate epoch may change while an event waits in this ticket. Pump
// validity is only the renderer-session lifetime generation; per-event pointer
// provenance carries and validates its own captured coordinate epoch.
static uint64_t CjguiOwnerPumpLiveSessionGeneration(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return 0;
    return atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session - 1],
        memory_order_acquire);
}

uint64_t cjgui_internal_renderer_trace_session_generation(uint64_t session) {
    return CjguiOwnerPumpLiveSessionGeneration(session);
}

static NSUInteger CjguiOwnerPumpTicketIndex(uint64_t session) {
    return session > 0 && session <= kCjguiSessionCapacity
        ? (NSUInteger)(session - 1) : NSNotFound;
}

static uint64_t CjguiOwnerPumpGlobalWorkRevisionBumpLocked(uint32_t category,
    uint64_t sourceSession, CjguiOwnerWaitNotifyFact *outFact) {
    CjguiOwnerWaitNotifyFact fact = CjguiOwnerWaitTraceNotification(category, sourceSession);
    if (gCjguiOwnerPumpGlobalWorkRevision != UINT64_MAX)
        gCjguiOwnerPumpGlobalWorkRevision += 1;
    fact.revision = gCjguiOwnerPumpGlobalWorkRevision;
    if (CjguiOwnerWaitTraceEnabled()) fact.monoNs = CjguiOwnerTraceNanoseconds();
    pthread_cond_broadcast(&gCjguiOwnerPumpTicketCondition);
    if (outFact) *outFact = fact;
    return fact.revision;
}

static void CjguiOwnerPumpTicketBumpRevisionLocked(CjguiOwnerPumpTicket *ticket) {
    if (ticket->workRevision == UINT64_MAX) {
        ticket->workRevision = 1;
        ticket->servicedWorkRevision = 0;
    } else {
        ticket->workRevision += 1;
    }
    pthread_cond_broadcast(&gCjguiOwnerPumpTicketCondition);
}

static void CjguiOwnerPumpTicketService(uint64_t session, NSUInteger index,
    uint64_t nonce, uint64_t sessionGeneration,
    uint64_t traceTurn, uint64_t traceDispatch, uint32_t tracePhase);

static void CjguiOwnerPumpTicketNoteWork(CJGuiInternalSession *session) {
    if (!session || session.destroyed || !session.rendererSessionToken) return;
    uint64_t sessionToken = session.rendererSessionToken;
    uint64_t generation = session.sessionGeneration;
    if (CjguiOwnerPumpLiveSessionGeneration(sessionToken) != generation) return;
    NSUInteger index = CjguiOwnerPumpTicketIndex(sessionToken);
    if (index == NSNotFound) return;

    uint64_t nonce = 0;
    uint64_t traceTurn = 0;
    uint64_t traceDispatch = 0;
    uint32_t tracePhase = 0;
    CjguiOwnerWaitNotifyFact notifyFact = {0};
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
    gCjguiOwnerPumpEmptyProofGeneration[index] = 0;
    (void)CjguiOwnerPumpGlobalWorkRevisionBumpLocked(CjguiOwnerWaitNotifyTicketWork,
        sessionToken, &notifyFact);
    if (ticket->state != CjguiOwnerPumpTicketEmpty &&
        ticket->session == sessionToken && ticket->sessionGeneration == generation) {
        CjguiOwnerPumpTicketBumpRevisionLocked(ticket);
        if (ticket->state == CjguiOwnerPumpTicketReady && ticket->wantsEvent &&
            ticket->status == CJGUI_INTERNAL_RENDERER_OK &&
            ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            ticket->workRevision != ticket->servicedWorkRevision) {
            // Reopen this empty ticket before the woken owner can consume NONE
            // and sleep on the new work revision with no Main service queued.
            ticket->state = CjguiOwnerPumpTicketPending;
            nonce = ticket->nonce;
            traceTurn = ticket->traceTurn;
            traceDispatch = ticket->traceDispatch;
            tracePhase = ticket->tracePhase;
        }
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerWaitTraceEmitNotify(&notifyFact, kCjguiSessionCapacity);
    if (nonce != 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            CjguiOwnerPumpTicketService(sessionToken, index, nonce, generation,
                traceTurn, traceDispatch, tracePhase);
        });
    }
}

int32_t cjgui_internal_renderer_observed_reduce_motion(uint64_t *outSeq, int32_t *outValue) {
    if (!outSeq || !outValue) return 0;
    uint64_t fact = atomic_load_explicit(&gCjguiObservedReduceMotionFact, memory_order_acquire);
    *outSeq = fact >> 1;
    *outValue = (int32_t)(fact & 1u);
    return 1;
}

uint64_t cjgui_internal_renderer_owner_work_revision(void) {
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    uint64_t revision = gCjguiOwnerPumpGlobalWorkRevision;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return revision;
}

void cjgui_internal_renderer_owner_notify_work(void) {
    CjguiOwnerWaitNotifyFact notifyFact = {0};
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    (void)CjguiOwnerPumpGlobalWorkRevisionBumpLocked(CjguiOwnerWaitNotifyGlobalWork,
        UINT64_MAX, &notifyFact);
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerWaitTraceEmitNotify(&notifyFact, kCjguiSessionCapacity);
    CjguiWakePendingPreparationAdvances();
}
