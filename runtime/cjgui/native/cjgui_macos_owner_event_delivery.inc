// Owner pump delivery, conversion and input provenance.

static CjguiInternalRendererStatus CjguiPumpEventWithTrace(uint64_t session, uint32_t timeoutMs,
    CjguiInternalRendererEvent *outEvent, uint64_t *outIdleWaitNs, CjguiInternalInputTrace *outTrace);

static void CjguiOwnerPumpTicketService(uint64_t session, NSUInteger index,
    uint64_t nonce, uint64_t sessionGeneration,
    uint64_t traceTurn, uint64_t traceDispatch, uint32_t tracePhase) {
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    uint64_t mainCpuStarted = mainStarted
        ? cjgui_internal_renderer_owner_thread_cpu_ns() : 0;
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
        session, traceTurn, traceDispatch, traceDispatch, sessionGeneration, tracePhase, 0);

    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiInternalRendererEvent event = {0};
    event.kind = CJGUI_INTERNAL_RENDERER_EVENT_NONE;
    uint64_t pointerGeneration = 0;
    uint64_t pointerCoordinateEpoch = 0;
    uint64_t pointerStreamGeneration = 0;
    uint64_t pointerStreamBindingEpoch = 0;
    uint64_t pointerStreamFirstSequence = 0;
    uint64_t pointerStreamLastSequence = 0;
    uint64_t pointerStreamPreviousSequence = 0;
    uint32_t pointerStreamPhase = 0;
    uint64_t inputGeneration = 0;
    uint64_t inputSequence = 0;
    uint64_t inputPreviousSequence = 0;
    uint32_t inputEventKind = 0;
    CjguiInternalInputTrace inputTrace = {0};
    CjguiInternalRendererPointerEventGeometry pointerGeometry = {0};
    CjguiInternalActivationPrefix activationPrefix = {0};
    CjguiInternalCommandSource commandSource = {0};
    uint64_t serviceWorkRevision = 0;

    uint64_t currentGeneration = CjguiOwnerPumpLiveSessionGeneration(session);
    BOOL ticketCurrent = NO;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    if (index < kCjguiSessionCapacity) {
        ticketCurrent = CjguiOwnerPumpTicketMatchesLocked(index, nonce, sessionGeneration);
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);

    CJGuiInternalSession *ctx = nil;
    if (ticketCurrent && currentGeneration != 0 &&
        currentGeneration == sessionGeneration && CjguiIsMainThread()) {
        ctx = CjguiLookupSession(session);
    }
    if (ctx && !ctx.destroyed && ctx.sessionGeneration == sessionGeneration)
        CjguiClearMainPumpedPointerCoordinateLifetime(ctx);
    if (ctx && !ctx.destroyed && ctx.sessionGeneration == sessionGeneration)
        CjguiClearMainPumpedPointerStream(ctx);
    if (ctx && !ctx.destroyed && ctx.sessionGeneration == sessionGeneration)
        CjguiClearMainPumpedInputProvenance(ctx);
    if (!ticketCurrent) {
        status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    } else if (currentGeneration == 0 || currentGeneration != sessionGeneration ||
        !ctx || ctx.destroyed || ctx.sessionGeneration != sessionGeneration) {
        status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    } else if (!gCjguiMainThreadDispatchEnabled) {
        status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    } else {
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testActivationPairTicketRequest = traceDispatch;
#endif
        gCjguiOwnerPumpServicingAsyncTicket = YES;
        BOOL wantsEvent = NO;
        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        if (CjguiOwnerPumpTicketMatchesLocked(index, nonce, sessionGeneration)) {
            wantsEvent = gCjguiOwnerPumpTickets[index].wantsEvent;
        serviceWorkRevision = gCjguiOwnerPumpTickets[index].workRevision;
        }
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        status = CjguiPumpEventWithTrace(session, 0, wantsEvent ? &event : NULL, NULL,
            CjguiInputTraceEnabled() ? &inputTrace : NULL);
#ifdef CJGUI_OWNER_PUMP_TESTING
        if (status == CJGUI_INTERNAL_RENDERER_OK &&
            event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            atomic_load_explicit(&gCjguiOwnerPumpTestEnqueueAfterEvent,
                memory_order_acquire) &&
            atomic_load_explicit(&gCjguiOwnerPumpTestAfterEventSession,
                memory_order_relaxed) == session) {
            bool expected = true;
            if (atomic_compare_exchange_strong_explicit(
                    &gCjguiOwnerPumpTestEnqueueAfterEvent, &expected, false,
                    memory_order_acq_rel, memory_order_acquire)) {
                uint32_t kind = atomic_load_explicit(&gCjguiOwnerPumpTestAfterEventKind,
                    memory_order_relaxed);
                (void)CjguiEnqueueInteraction(ctx, kind, 0, @"ready-event-preserve", 0, 0);
            }
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK &&
            event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            atomic_load_explicit(&gCjguiOwnerPumpTestEnqueueBeforeReadyNonePublish,
                memory_order_acquire) &&
            atomic_load_explicit(&gCjguiOwnerPumpTestEnqueueSession,
                memory_order_relaxed) == session) {
            bool expected = true;
            if (atomic_compare_exchange_strong_explicit(
                    &gCjguiOwnerPumpTestEnqueueBeforeReadyNonePublish, &expected, false,
                    memory_order_acq_rel, memory_order_acquire)) {
                uint32_t kind = atomic_load_explicit(&gCjguiOwnerPumpTestEnqueueKind,
                    memory_order_relaxed);
                pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
                CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
                atomic_store_explicit(&gCjguiOwnerPumpTestPublishRaceNonce, ticket->nonce,
                    memory_order_relaxed);
                atomic_store_explicit(&gCjguiOwnerPumpTestPublishRaceNextNonce,
                    gCjguiOwnerPumpTicketNextNonce, memory_order_relaxed);
                pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
                (void)CjguiEnqueueInteraction(ctx, kind, 0, @"publish-race", 0, 0);
            }
        }
#endif
        gCjguiOwnerPumpServicingAsyncTicket = NO;
        activationPrefix = ctx.pumpedActivationPrefix;
        ctx.pumpedActivationPrefix = (CjguiInternalActivationPrefix){0};
        if (ctx.pumpedCommandSource.originEventKind==event.kind)
            commandSource=ctx.pumpedCommandSource;
        if (status == CJGUI_INTERNAL_RENDERER_OK &&
            event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            ctx.pumpedPointerGeometry.present == 1 &&
            ctx.pumpedPointerGeometry.kind == event.kind) {
            pointerGeometry = ctx.pumpedPointerGeometry;
        }
        (void)cjgui_internal_renderer_main_pumped_pointer_coordinate_lifetime(
            session, &pointerGeneration, &pointerCoordinateEpoch);
        CjguiClearMainPumpedPointerCoordinateLifetime(ctx);
        (void)cjgui_internal_renderer_main_pumped_pointer_fifo(session,
            &pointerStreamGeneration, &pointerStreamBindingEpoch,
            &pointerStreamFirstSequence, &pointerStreamLastSequence,
            &pointerStreamPreviousSequence, &pointerStreamPhase);
        CjguiClearMainPumpedPointerStream(ctx);
        (void)cjgui_internal_renderer_main_pumped_input_provenance(session,
            &inputGeneration, &inputSequence, &inputPreviousSequence, &inputEventKind);
        CjguiClearMainPumpedInputProvenance(ctx);
        CjguiTraceOwnerPhase(session, "pump.before_idle.main", mainStarted);
    }

    // Publish the trace edge before the READY state becomes visible to the
    // owner. Otherwise owner_return could race ahead of main_exit in the ring.
    CjguiTraceOwnerCpuSpan(session, "pump.before_idle.main", mainStarted, mainCpuStarted);
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
        session, traceTurn, traceDispatch, traceDispatch, sessionGeneration, tracePhase, 0);

    BOOL reserviceForNewWork = NO;
    CjguiOwnerWaitNotifyFact readyNotifyFact = {0};
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    if (index < kCjguiSessionCapacity &&
        CjguiOwnerPumpTicketMatchesLocked(index, nonce, sessionGeneration)) {
        CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
        ticket->status = status;
        ticket->canReuseEmptyProof = !ctx.pendingInteractions.count &&
            !ctx.pendingTransferTerminalFacts.count && !ctx.pendingInputQueueFullNotice &&
            !ctx.closeRequested && !ctx.retiringComposablePreparations.count &&
            !ctx.retiringSourceProxyPreparations.count && !ctx.sourceProxyPreparation;
        ticket->event = event;
        ticket->inputTrace = (status == CJGUI_INTERNAL_RENDERER_OK && event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE)
            ? inputTrace : (CjguiInternalInputTrace){0};
        ticket->pointerSessionGeneration = pointerGeneration;
        ticket->pointerCoordinateEpoch = pointerCoordinateEpoch;
        ticket->pointerStreamSessionGeneration = pointerStreamGeneration;
        ticket->pointerStreamBindingEpoch = pointerStreamBindingEpoch;
        ticket->pointerStreamFirstSequence = pointerStreamFirstSequence;
        ticket->pointerStreamLastSequence = pointerStreamLastSequence;
        ticket->pointerStreamPreviousSequence = pointerStreamPreviousSequence;
        ticket->pointerStreamPhase = pointerStreamPhase;
        ticket->inputSessionGeneration = inputGeneration;
        ticket->inputSequence = inputSequence;
        ticket->inputPreviousSequence = inputPreviousSequence;
        ticket->inputEventKind = inputEventKind;
        ticket->pointerGeometry = pointerGeometry;
        ticket->activationPrefix = activationPrefix;
        ticket->commandSource = commandSource;
        ticket->servicedWorkRevision = serviceWorkRevision;
        if (status == CJGUI_INTERNAL_RENDERER_OK &&
            event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            ticket->workRevision != serviceWorkRevision) {
            // Work arrived after the main service checked an empty FIFO but
            // before READY_NONE was published. Keep the nonce and deadline.
            ticket->state = CjguiOwnerPumpTicketPending;
            reserviceForNewWork = YES;
        } else {
            ticket->servicedWorkRevision = ticket->workRevision;
            ticket->state = CjguiOwnerPumpTicketReady;
            if (status == CJGUI_INTERNAL_RENDERER_OK &&
                event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE) {
                (void)CjguiOwnerPumpGlobalWorkRevisionBumpLocked(CjguiOwnerWaitNotifyReadyEvent,
                    session, &readyNotifyFact);
            } else if (ticket->refreshDemandNoted) {
                // The refresh gate was held by this exact acquisition request.
                // Its empty completion releases that gate, so it belongs to
                // the existing global revision/shared-wait wake mechanism.
                (void)CjguiOwnerPumpGlobalWorkRevisionBumpLocked(
                    CjguiOwnerWaitNotifyRefreshDemand, session, &readyNotifyFact);
            }
            ticket->refreshDemandNoted = NO;
        }
        pthread_cond_broadcast(&gCjguiOwnerPumpTicketCondition);
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerWaitTraceEmitNotify(&readyNotifyFact, kCjguiSessionCapacity);
    if (reserviceForNewWork) {
        dispatch_async(dispatch_get_main_queue(), ^{
            CjguiOwnerPumpTicketService(session, index, nonce,
                sessionGeneration, traceTurn, traceDispatch, tracePhase);
        });
    }
}

static CjguiInternalRendererStatus CjguiOwnerPumpWaitRemaining(uint64_t deadlineMicros,
    uint64_t session, NSUInteger index, uint64_t nonce,
    uint64_t sessionGeneration, uint64_t *outIdleWaitNs) {
    BOOL traceIdle = CjguiOwnerPhaseTraceEnabled() || getenv("CJGUI_OWNER_TURN_TRACE") != NULL;
    int waitResult = 0;
    mach_timebase_info_data_t timebase = {0};
    if (outIdleWaitNs || traceIdle) mach_timebase_info(&timebase);
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    for (;;) {
        uint64_t now = CjguiCaretBlinkClockMicros();
        if (now >= deadlineMicros) break;
        CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
        BOOL sameTicket = ticket->session == session && ticket->nonce == nonce &&
            ticket->sessionGeneration == sessionGeneration;
        BOOL pending = sameTicket && ticket->state == CjguiOwnerPumpTicketPending;
        BOOL readyNone = sameTicket && ticket->state == CjguiOwnerPumpTicketReady &&
            ticket->status == CJGUI_INTERNAL_RENDERER_OK &&
            ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE;
        if (!pending && !readyNone) break;
        if (readyNone && ticket->workRevision != ticket->servicedWorkRevision) {
            // Reopen this same ticket exactly once for the newest revision.
            // The owner never blocks on AppKit while holding this lock.
            ticket->state = CjguiOwnerPumpTicketPending;
            uint64_t traceTurn = ticket->traceTurn;
            uint64_t traceDispatch = ticket->traceDispatch;
            uint32_t tracePhase = ticket->tracePhase;
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            dispatch_async(dispatch_get_main_queue(), ^{
                CjguiOwnerPumpTicketService(session, index, nonce,
                    sessionGeneration, traceTurn, traceDispatch, tracePhase);
            });
            pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
            continue;
        }
        uint64_t remaining = deadlineMicros - now;
        struct timespec delay = { .tv_sec = (time_t)(remaining / 1000000),
            .tv_nsec = (long)((remaining % 1000000) * 1000) };
        uint64_t waitStartedTicks = mach_absolute_time();
        waitResult = pthread_cond_timedwait_relative_np(&gCjguiOwnerPumpTicketCondition,
            &gCjguiOwnerPumpTicketLock, &delay);
        uint64_t waitEndedTicks = mach_absolute_time();
        if (outIdleWaitNs || traceIdle) {
            uint64_t durationNs = (uint64_t)(((__uint128_t)(waitEndedTicks - waitStartedTicks) *
                timebase.numer) / MAX((uint32_t)1, timebase.denom));
            uint64_t endedNs = CjguiOwnerTraceNanoseconds();
            uint64_t startedNs = endedNs >= durationNs ? endedNs - durationNs : 0;
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            if (outIdleWaitNs) *outIdleWaitNs += durationNs;
            if (traceIdle) CjguiTraceOwnerIdleWait(session, startedNs, endedNs);
            pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        }
        if (waitResult != 0 && waitResult != ETIMEDOUT && waitResult != EINTR) break;
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return waitResult == 0 || waitResult == ETIMEDOUT || waitResult == EINTR
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_pump_event(uint64_t session,
                                   uint32_t timeoutMs,
                                   CjguiInternalRendererEvent *outEvent) {
    return cjgui_internal_renderer_pump_event_measured(session, timeoutMs, outEvent, NULL);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_pump_event_measured(uint64_t session, uint32_t timeoutMs,
    CjguiInternalRendererEvent *outEvent, uint64_t *outIdleWaitNs) {
    return CjguiPumpEventWithTrace(session, timeoutMs, outEvent, outIdleWaitNs, NULL);
}
CjguiInternalRendererStatus cjgui_internal_renderer_pump_event_with_input_trace(
    uint64_t session, uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent,
    uint64_t *outIdleWaitNs, CjguiInternalInputTrace *outTrace) {
    CjguiInternalInputTrace local = {0};
    if (outTrace) *outTrace = local;
    CjguiInternalRendererStatus status = CjguiPumpEventWithTrace(session, timeoutMs, outEvent,
        outIdleWaitNs, CjguiInputTraceEnabled() ? &local : NULL);
    if (outTrace && status == CJGUI_INTERNAL_RENDERER_OK && outEvent &&
        outEvent->kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE && local.rawId)
        *outTrace = local;
    return status;
}
static CjguiInternalRendererStatus CjguiPumpEventWithTrace(uint64_t session, uint32_t timeoutMs,
    CjguiInternalRendererEvent *outEvent, uint64_t *outIdleWaitNs, CjguiInternalInputTrace *outTrace) {
    if (outTrace) *outTrace = (CjguiInternalInputTrace){0};
    if (outIdleWaitNs) *outIdleWaitNs = 0;
    if (outEvent) {
        memset(outEvent, 0, sizeof(CjguiInternalRendererEvent));
        outEvent->kind = CJGUI_INTERNAL_RENDERER_EVENT_NONE;
    }
    cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(session, 0, 0);
    cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(session, 0, 0, 0, 0, 0, 0);
    cjgui_internal_renderer_publish_owner_consumed_input_provenance(session, 0, 0, 0, 0);
    if (!gCjguiOwnerPumpServicingAsyncTicket)
        CjguiClearOwnerConsumedPointerGeometry(session);
    if (!gCjguiOwnerPumpServicingAsyncTicket)
        CjguiPublishConsumedCommandSource(session,(CjguiInternalCommandSource){0});
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        // The owner never waits for AppKit's queue. One ticket owns one POD
        // result; the caller's outEvent address never crosses this boundary.
        uint64_t waitMicros = (uint64_t)timeoutMs * 1000;
        uint64_t maxWaitMicros = (uint64_t)(kCjguiPumpTimeoutMaxSeconds * 1000000.0);
        if (maxWaitMicros > 16000) maxWaitMicros = 16000;
        if (waitMicros > maxWaitMicros) waitMicros = maxWaitMicros;
        uint64_t deadline = CjguiCaretBlinkClockMicros() + waitMicros;
        uint64_t sessionGeneration = CjguiOwnerPumpLiveSessionGeneration(session);
        NSUInteger index = CjguiOwnerPumpTicketIndex(session);
        if (index == NSNotFound || sessionGeneration == 0) {
            if (index != NSNotFound) {
                pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
                memset(&gCjguiOwnerPumpTickets[index], 0, sizeof(gCjguiOwnerPumpTickets[index]));
                pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            }
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        }

        uint64_t phaseStarted = cjgui_internal_renderer_owner_trace_ns();
        uint64_t ticketNonce = 0;
        uint64_t traceTurn = 0;
        uint64_t traceDispatch = 0;
        uint32_t tracePhase = CJGUI_OWNER_PHASE_PUMP_BEFORE_IDLE;
        BOOL submitNewTicket = NO;
        BOOL consumedTicket = NO;
        CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_OK;
        CjguiInternalRendererEvent deliveredEvent = {0};
        CjguiInternalInputTrace deliveredInputTrace = {0};
        deliveredEvent.kind = CJGUI_INTERNAL_RENDERER_EVENT_NONE;
        uint64_t deliveredPointerGeneration = 0;
        uint64_t deliveredPointerEpoch = 0;
        uint64_t deliveredPointerStreamGeneration = 0;
        uint64_t deliveredPointerStreamBindingEpoch = 0;
        uint64_t deliveredPointerStreamFirstSequence = 0;
        uint64_t deliveredPointerStreamLastSequence = 0;
        uint64_t deliveredPointerStreamPreviousSequence = 0;
        uint32_t deliveredPointerStreamPhase = 0;
        uint64_t deliveredInputGeneration = 0;
        uint64_t deliveredInputSequence = 0;
        uint64_t deliveredInputPreviousSequence = 0;
        uint32_t deliveredInputEventKind = 0;
        CjguiInternalRendererPointerEventGeometry deliveredGeometry = {0};
        CjguiInternalActivationPrefix deliveredActivationPrefix = {0};
        CjguiInternalCommandSource deliveredCommandSource = {0};

        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
        BOOL readyEventCanDeliver = ticket->event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE && outEvent;
        BOOL readyNoEventCanReturn = ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            (ticket->status != CJGUI_INTERNAL_RENDERER_OK || waitMicros == 0);
        if (ticket->state != CjguiOwnerPumpTicketEmpty &&
            (ticket->session != session || ticket->sessionGeneration != sessionGeneration)) {
            memset(ticket, 0, sizeof(*ticket));
        }
        if (ticket->state==CjguiOwnerPumpTicketEmpty && waitMicros==0 && outEvent &&
            gCjguiOwnerPumpEmptyProofGeneration[index]==sessionGeneration) {
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            if (CjguiOwnerPumpRetireIfSessionChanged(session,index,0,sessionGeneration))
                return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            CjguiPublishConsumedActivationPrefix(session,sessionGeneration,
                (CjguiInternalActivationPrefix){0});
            CjguiTraceOwnerPhase(session,"pump.before_idle.cached_empty",phaseStarted);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (ticket->state == CjguiOwnerPumpTicketReady &&
            (readyEventCanDeliver || readyNoEventCanReturn)) {
            ticketNonce = ticket->nonce;
            traceTurn = ticket->traceTurn;
            traceDispatch = ticket->traceDispatch;
            tracePhase = ticket->tracePhase;
            result = ticket->status;
            deliveredEvent = ticket->event;
            deliveredInputTrace = ticket->inputTrace;
            deliveredPointerGeneration = ticket->pointerSessionGeneration;
            deliveredPointerEpoch = ticket->pointerCoordinateEpoch;
            deliveredPointerStreamGeneration = ticket->pointerStreamSessionGeneration;
            deliveredPointerStreamBindingEpoch = ticket->pointerStreamBindingEpoch;
            deliveredPointerStreamFirstSequence = ticket->pointerStreamFirstSequence;
            deliveredPointerStreamLastSequence = ticket->pointerStreamLastSequence;
            deliveredPointerStreamPreviousSequence = ticket->pointerStreamPreviousSequence;
            deliveredPointerStreamPhase = ticket->pointerStreamPhase;
            deliveredInputGeneration = ticket->inputSessionGeneration;
            deliveredInputSequence = ticket->inputSequence;
            deliveredInputPreviousSequence = ticket->inputPreviousSequence;
            deliveredInputEventKind = ticket->inputEventKind;
            deliveredGeometry = ticket->pointerGeometry;
            deliveredActivationPrefix = ticket->activationPrefix;
            deliveredCommandSource = ticket->commandSource;
            CjguiOwnerPumpRememberEmptyLocked(index,ticket);
            memset(ticket, 0, sizeof(*ticket));
            consumedTicket = YES;
        } else if (ticket->state == CjguiOwnerPumpTicketReady &&
            ((ticket->event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE && !outEvent) ||
             (ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
              ticket->status == CJGUI_INTERNAL_RENDERER_OK))) {
            // Keep a READY event until the owner provides an output buffer.
            // A successful NONE result with positive timeout remains in the
            // bounded idle wait below instead of causing a busy poll loop.
            ticketNonce = ticket->nonce;
            traceTurn = ticket->traceTurn;
            traceDispatch = ticket->traceDispatch;
            tracePhase = ticket->tracePhase;
            if (ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE && outEvent &&
                !ticket->wantsEvent) {
                ticket->wantsEvent = YES;
                CjguiOwnerPumpTicketBumpRevisionLocked(ticket);
            }
        } else if (ticket->state == CjguiOwnerPumpTicketEmpty) {
            if (gCjguiOwnerPumpTicketNextNonce == UINT64_MAX) {
                pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ticketNonce = gCjguiOwnerPumpTicketNextNonce++;
            traceTurn = CjguiOwnerTraceCurrentTurn();
            ticket->state = CjguiOwnerPumpTicketPending;
            ticket->session = session;
            ticket->sessionGeneration = sessionGeneration;
            ticket->nonce = ticketNonce;
            ticket->traceTurn = traceTurn;
            ticket->tracePhase = tracePhase;
            ticket->wantsEvent = outEvent != NULL;
            ticket->refreshDemandNoted = NO;
            ticket->status = CJGUI_INTERNAL_RENDERER_OK;
            memset(&ticket->event, 0, sizeof(ticket->event));
            ticket->event.kind = CJGUI_INTERNAL_RENDERER_EVENT_NONE;
            submitNewTicket = YES;
        } else {
            ticketNonce = ticket->nonce;
            traceTurn = ticket->traceTurn;
            traceDispatch = ticket->traceDispatch;
            tracePhase = ticket->tracePhase;
            if (ticket->state == CjguiOwnerPumpTicketPending && outEvent && !ticket->wantsEvent) {
                ticket->wantsEvent = YES;
                CjguiOwnerPumpTicketBumpRevisionLocked(ticket);
            }
        }
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);

        if (consumedTicket) {
            if (CjguiOwnerPumpRetireIfSessionChanged(session, index, ticketNonce,
                    sessionGeneration)) {
                CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
                CjguiTraceOwnerPhase(session, "pump.before_idle.stale_return", phaseStarted);
                return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            }
            if (outEvent) *outEvent = deliveredEvent;
            if (outTrace && result == CJGUI_INTERNAL_RENDERER_OK && outEvent &&
                deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE) {
                *outTrace = deliveredInputTrace;
                outTrace->pumpPath = 2;
            }
            if (deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
                deliveredPointerGeneration == sessionGeneration && deliveredPointerEpoch != 0) {
                cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(
                    session, deliveredPointerGeneration, deliveredPointerEpoch);
            }
            if (deliveredEvent.kind == deliveredPointerStreamPhase &&
                deliveredPointerStreamGeneration == sessionGeneration &&
                deliveredPointerStreamBindingEpoch != 0) {
                cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(session,
                    deliveredPointerStreamGeneration, deliveredPointerStreamBindingEpoch,
                    deliveredPointerStreamFirstSequence, deliveredPointerStreamLastSequence,
                    deliveredPointerStreamPreviousSequence, deliveredPointerStreamPhase);
            }
            if (deliveredEvent.kind == deliveredInputEventKind && deliveredInputEventKind != 0 &&
                deliveredInputGeneration == sessionGeneration && deliveredInputSequence != 0) {
                cjgui_internal_renderer_publish_owner_consumed_input_provenance(session,
                    deliveredInputGeneration, deliveredInputSequence, deliveredInputPreviousSequence,
                    deliveredInputEventKind);
            }
            if (deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
                deliveredGeometry.present == 1 && deliveredGeometry.kind == deliveredEvent.kind) {
                CjguiPublishOwnerConsumedPointerGeometry(session, sessionGeneration,
                    CjguiCurrentNativeThreadId(), deliveredGeometry);
            } else {
                CjguiClearOwnerConsumedPointerGeometry(session);
            }
            CjguiPublishConsumedActivationPrefix(session, sessionGeneration, deliveredActivationPrefix);
            CjguiPublishConsumedCommandSource(session,deliveredCommandSource);
            CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
            CjguiTraceOwnerPhase(session, "pump.before_idle.consume", phaseStarted);
            return result;
        }

        if (submitNewTicket) {
            phaseStarted = cjgui_internal_renderer_owner_trace_ns();
            traceDispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, traceTurn,
                0, sessionGeneration, tracePhase, 0);
            pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
            ticket = &gCjguiOwnerPumpTickets[index];
            if (CjguiOwnerPumpTicketMatchesLocked(index, ticketNonce, sessionGeneration)) {
                ticket->traceDispatch = traceDispatch;
            }
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            dispatch_async(dispatch_get_main_queue(), ^{
                CjguiOwnerPumpTicketService(session, index, ticketNonce,
                    sessionGeneration, traceTurn, traceDispatch, tracePhase);
            });
            CjguiTraceOwnerPhase(session, "pump.before_idle.submit", phaseStarted);
        } else {
            CjguiTraceOwnerPhase(session, "pump.before_idle.pending", phaseStarted);
        }

        CjguiInternalRendererStatus waitStatus = CjguiOwnerPumpWaitRemaining(
            deadline, session, index, ticketNonce, sessionGeneration,
            outIdleWaitNs);
        if (waitStatus != CJGUI_INTERNAL_RENDERER_OK) {
            if (CjguiOwnerPumpRetireIfSessionChanged(session, index, ticketNonce,
                    sessionGeneration)) {
                CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
                return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            }
            return waitStatus;
        }

        // If main serviced this ticket inside the caller's existing bounded
        // idle interval, consume that READY POD before returning. A ticket
        // whose queue wait outlives the interval remains intact for the next
        // owner poll; the asynchronous callback never writes to outEvent.
        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        ticket = &gCjguiOwnerPumpTickets[index];
        if (ticket->state == CjguiOwnerPumpTicketReady &&
            ticket->session == session &&
            ticket->sessionGeneration == sessionGeneration &&
            (ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE || outEvent)) {
            ticketNonce = ticket->nonce;
            traceTurn = ticket->traceTurn;
            traceDispatch = ticket->traceDispatch;
            tracePhase = ticket->tracePhase;
            result = ticket->status;
            deliveredEvent = ticket->event;
            deliveredInputTrace = ticket->inputTrace;
            deliveredPointerGeneration = ticket->pointerSessionGeneration;
            deliveredPointerEpoch = ticket->pointerCoordinateEpoch;
            deliveredPointerStreamGeneration = ticket->pointerStreamSessionGeneration;
            deliveredPointerStreamBindingEpoch = ticket->pointerStreamBindingEpoch;
            deliveredPointerStreamFirstSequence = ticket->pointerStreamFirstSequence;
            deliveredPointerStreamLastSequence = ticket->pointerStreamLastSequence;
            deliveredPointerStreamPreviousSequence = ticket->pointerStreamPreviousSequence;
            deliveredPointerStreamPhase = ticket->pointerStreamPhase;
            deliveredInputGeneration = ticket->inputSessionGeneration;
            deliveredInputSequence = ticket->inputSequence;
            deliveredInputPreviousSequence = ticket->inputPreviousSequence;
            deliveredInputEventKind = ticket->inputEventKind;
            deliveredGeometry = ticket->pointerGeometry;
            deliveredActivationPrefix = ticket->activationPrefix;
            deliveredCommandSource = ticket->commandSource;
            CjguiOwnerPumpRememberEmptyLocked(index,ticket);
            memset(ticket, 0, sizeof(*ticket));
            consumedTicket = YES;
        }
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        if (consumedTicket) {
            if (CjguiOwnerPumpRetireIfSessionChanged(session, index, ticketNonce,
                    sessionGeneration)) {
                CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
                CjguiTraceOwnerPhase(session, "pump.before_idle.stale_return", phaseStarted);
                return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            }
            if (outEvent) *outEvent = deliveredEvent;
            if (outTrace && result == CJGUI_INTERNAL_RENDERER_OK && outEvent &&
                deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE) {
                *outTrace = deliveredInputTrace;
                outTrace->pumpPath = 3;
            }
            if (deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
                deliveredPointerGeneration == sessionGeneration && deliveredPointerEpoch != 0) {
                cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(
                    session, deliveredPointerGeneration, deliveredPointerEpoch);
            }
            if (deliveredEvent.kind == deliveredPointerStreamPhase &&
                deliveredPointerStreamGeneration == sessionGeneration &&
                deliveredPointerStreamBindingEpoch != 0) {
                cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(session,
                    deliveredPointerStreamGeneration, deliveredPointerStreamBindingEpoch,
                    deliveredPointerStreamFirstSequence, deliveredPointerStreamLastSequence,
                    deliveredPointerStreamPreviousSequence, deliveredPointerStreamPhase);
            }
            if (deliveredEvent.kind == deliveredInputEventKind && deliveredInputEventKind != 0 &&
                deliveredInputGeneration == sessionGeneration && deliveredInputSequence != 0) {
                cjgui_internal_renderer_publish_owner_consumed_input_provenance(session,
                    deliveredInputGeneration, deliveredInputSequence, deliveredInputPreviousSequence,
                    deliveredInputEventKind);
            }
            if (deliveredEvent.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
                deliveredGeometry.present == 1 && deliveredGeometry.kind == deliveredEvent.kind) {
                CjguiPublishOwnerConsumedPointerGeometry(session, sessionGeneration,
                    CjguiCurrentNativeThreadId(), deliveredGeometry);
            } else {
                CjguiClearOwnerConsumedPointerGeometry(session);
            }
            CjguiPublishConsumedActivationPrefix(session, sessionGeneration, deliveredActivationPrefix);
            CjguiPublishConsumedCommandSource(session,deliveredCommandSource);
            CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
            CjguiTraceOwnerPhase(session, "pump.before_idle.consume", phaseStarted);
            return result;
        }
        if (CjguiOwnerPumpRetireIfSessionChanged(session, index, ticketNonce,
                sessionGeneration)) {
            CjguiOwnerPumpTraceReturn(session, traceTurn, traceDispatch, sessionGeneration, tracePhase);
            CjguiTraceOwnerPhase(session, "pump.before_idle.stale_return", phaseStarted);
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        }
        return waitStatus;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    CjguiClearMainPumpedPointerCoordinateLifetime(ctx);
    CjguiClearMainPumpedPointerStream(ctx);
    CjguiClearMainPumpedInputProvenance(ctx);
    CjguiRetireComposablePreparationUnit(ctx);
    CjguiRetireSourceProxyPreparationUnit(ctx);
    ctx.pumpedPointerGeometry = (CjguiInternalRendererPointerEventGeometry){0};
    ctx.pumpedActivationPrefix = (CjguiInternalActivationPrefix){0};
    ctx.pumpedInstalledRangeInteraction = nil;
    NSTimeInterval timeoutSeconds = (NSTimeInterval)timeoutMs / 1000.0;
    if (timeoutSeconds > kCjguiPumpTimeoutMaxSeconds) {
        timeoutSeconds = kCjguiPumpTimeoutMaxSeconds;
    }
    if (timeoutSeconds < 0) {
        timeoutSeconds = 0;
    }

    // A Cangjie UI task can run directly on the macOS process main thread.
    // Return an already-queued owner event first: waiting for a new AppKit
    // event here would add the full idle interval to input that the native
    // bridge has already accepted.  Keep the FIFO itself below so this does
    // not alter target identity or close semantics.  With no owner-visible
    // event, this remains the single bounded AppKit acquisition point.
    if (ctx.pendingInteractions.count == 0 && ctx.pendingTransferTerminalFacts.count > 0) {
        [ctx.pendingInteractions addObject:ctx.pendingTransferTerminalFacts.firstObject];
        [ctx.pendingTransferTerminalFacts removeObjectAtIndex:0];
    }
    BOOL hasImmediateOwnerEvent = outEvent &&
        (ctx.pendingInteractions.count > 0 || ctx.pendingTransferTerminalFacts.count > 0 ||
         ctx.pendingInputQueueFullNotice || ctx.closeRequested);
    // Bounded, opt-in trace for a posted IME terminal that never reaches the
    // in-process NSEvent monitor. A successful CGEventPost is not a delivery
    // receipt; distinguish AppKit acquisition starvation from routing/IMK.
    static uint64_t imeTracePumps = 0, imeTraceOwnerSkips = 0, imeTraceDragSkips = 0;
    static uint64_t imeTraceAcquired = 0, imeTraceKeys = 0;
    BOOL traceImePump = getenv("CJGUI_TRACE_IME_PUMP") != NULL;
    if (traceImePump) {
        imeTracePumps += 1;
        if (hasImmediateOwnerEvent) imeTraceOwnerSkips += 1;
        if (gCjguiActiveDataTransferDragSessions != 0) imeTraceDragSkips += 1;
    }
    if (hasImmediateOwnerEvent && (ctx.window.inLiveResize || ctx.composableSceneOverlay.pressedNodeId != 0)) {
        CjguiTraceWindowInputGeometry(ctx, "owner_skip", nil);
    }
    if (!atomic_load_explicit(&gCjguiLauncherOwnsEventLoop, memory_order_acquire) &&
        !hasImmediateOwnerEvent &&
        gCjguiActiveDataTransferDragSessions == 0) {
        NSDate *untilDate = [NSDate dateWithTimeIntervalSinceNow:timeoutSeconds];
        // Do not use an unbounded AppKit loop here: the Cangjie owner must
        // regain control after at most the requested pump interval to apply
        // intent and project the real shared state.
        BOOL traceIdle = CjguiOwnerPhaseTraceEnabled() || getenv("CJGUI_OWNER_TURN_TRACE") != NULL;
        uint64_t idleStarted = (outIdleWaitNs || traceIdle) ? CjguiOwnerTraceNanoseconds() : 0;
        NSEvent *event = [ctx.app nextEventMatchingMask:NSEventMaskAny
                                              untilDate:untilDate
                                                 inMode:NSDefaultRunLoopMode
                                                dequeue:YES];
    if (idleStarted) {
            uint64_t ended = CjguiOwnerTraceNanoseconds();
            if (outIdleWaitNs) *outIdleWaitNs += ended - idleStarted;
            if (traceIdle) CjguiTraceOwnerIdleWait(session, idleStarted, ended);
        }
        if (event) {
            BOOL tracePointer = event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeLeftMouseUp ||
                event.type == NSEventTypeLeftMouseDragged;
            if (tracePointer) CjguiTraceWindowInputGeometry(ctx, "acquire_before", event);
            if (traceImePump) {
                imeTraceAcquired += 1;
                if (event.type == NSEventTypeKeyDown) {
                    imeTraceKeys += 1;
                    fprintf(stderr, "CJGUI_IME_PUMP_KEY keycode=%d session=%llu pending=%lu\n",
                            (int)event.keyCode, (unsigned long long)ctx.rendererSessionToken,
                            (unsigned long)ctx.pendingInteractions.count);
                }
            }
            uint64_t sendEventStarted = cjgui_internal_renderer_owner_trace_ns();
            [ctx.app sendEvent:event];
            CjguiTraceOwnerPhase(session, "pump.send_event", sendEventStarted);
            if (tracePointer) CjguiTraceWindowInputGeometry(ctx, "acquire_after", event);
            if (traceImePump && (event.type == NSEventTypeLeftMouseDown ||
                event.type == NSEventTypeLeftMouseUp || event.type == NSEventTypeRightMouseDown ||
                event.type == NSEventTypeRightMouseUp)) {
                fprintf(stderr, "CJGUI_IME_PUMP_POINTER type=%lu session=%llu scene=%llu "
                    "window=%ld point=%.3f,%.3f pressed=%llu active=%llu pending=%lu\n",
                    (unsigned long)event.type, (unsigned long long)ctx.rendererSessionToken,
                    (unsigned long long)ctx.composableSceneVersion, (long)event.windowNumber,
                    event.locationInWindow.x, event.locationInWindow.y,
                    (unsigned long long)ctx.composableSceneOverlay.pressedNodeId,
                    (unsigned long long)ctx.composableSceneOverlay.activeNodeId,
                    (unsigned long)ctx.pendingInteractions.count);
            }
        }
    }
    if (traceImePump && imeTracePumps % 100 == 0) {
        fprintf(stderr, "CJGUI_IME_PUMP_SUMMARY pumps=%llu owner_skips=%llu drag_skips=%llu "
                "acquired=%llu keys=%llu pending=%lu transfer=%lu\n",
                (unsigned long long)imeTracePumps, (unsigned long long)imeTraceOwnerSkips,
                (unsigned long long)imeTraceDragSkips, (unsigned long long)imeTraceAcquired,
                (unsigned long long)imeTraceKeys, (unsigned long)ctx.pendingInteractions.count,
                (unsigned long)ctx.pendingTransferTerminalFacts.count);
    }

    // Refresh window content if size changed during the pump.
    if (ctx.window) {
        [ctx.view updateDrawableSize];
    }

    if (outEvent) ctx.pumpedCommandSource=(CjguiInternalCommandSource){0};
    if (outEvent && ctx.pendingInteractions.count > 0) {
        for(NSUInteger work=0;work<kCjguiPendingInteractionCapacity;work++) {
            CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
            if(!head) return CJGUI_INTERNAL_RENDERER_OK;
            if(!head.originalCommandKey && !head.afterCaretTextInput)break;
            BOOL progressed=head.originalCommandKey ? CjguiMaterializeOriginalCommandKeyAtHead(ctx)
                : CjguiMaterializeAfterCaretInputAtHead(ctx);
            if(!progressed || ctx.pendingInteractions.firstObject==head)return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (ctx.pendingInteractions.count == 0 || ctx.pendingInteractions.firstObject.kind==CJGUI_INTERNAL_RENDERER_EVENT_NONE)
            return CJGUI_INTERNAL_RENDERER_OK;
        CJGuiInternalQueuedInteraction *interaction = ctx.pendingInteractions.firstObject;
        if (interaction.caretInputBranch) {
            CjguiCaretInputBranch *branch=interaction.caretInputBranch;
            if(CjguiInteractionHasOwnerReceiptPolicy(interaction) && !CjguiOwnerCommandDeclarationMatches(ctx,interaction)) {
                CjguiRejectCaretInputBranch(ctx,branch,"owner_command_declaration_retired");return CJGUI_INTERNAL_RENDERER_OK;
            }
            BOOL ownerCommand=CjguiOwnerCommandSourceMatches(ctx,interaction);
            if((CjguiOwnerHandoffPresentationPending(interaction.ownerHandoff) ||
                CjguiOwnerHandoffPresentationPending(branch.ownerHandoff)) && !ownerCommand)
                return CJGUI_INTERNAL_RENDERER_OK;
            if(interaction.ownerHandoff && !interaction.ownerHandoff.valid) {
                CjguiRejectCaretInputBranch(ctx,branch,"owner_handoff_input_retired");return CJGUI_INTERNAL_RENDERER_OK;
            }
            if(ctx.activeCaretNavigation || (!ownerCommand && branch.settledSequence<interaction.inputPreviousSequence))
                return CJGUI_INTERNAL_RENDERER_OK;
            if(!branch.valid || (!ownerCommand && (branch.settledSequence!=interaction.inputPreviousSequence ||
                !CjguiCaretSnapshotMatchesActual(ctx,branch.result)))) {
                CjguiRejectCaretInputBranch(ctx,branch,"navigation_predecessor_not_actual");return CJGUI_INTERNAL_RENDERER_OK;
            }
            if(CjguiInteractionHasOwnerReceiptPolicy(interaction) && !ownerCommand) {
                CjguiRejectCaretInputBranch(ctx,branch,"owner_command_source_refused");return CJGUI_INTERNAL_RENDERER_OK;
            }
            if(ownerCommand) {
                CjguiOwnerSelectionHandoff *previous=ctx.ownerSelectionHandoff;
                BOOL continuation=CjguiOwnerHandoffPresentationPending(previous);
                uint64_t charge=kCjguiOwnerCommandMetadataBytes+(continuation ? 0 : branch.result.body.length);
                if((continuation && previous.ownerReceiptDepth>=kCjguiPendingInteractionCapacity) ||
                    charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge)
                    return CJGUI_INTERNAL_RENDERER_OK;
                interaction.ownerCommandAdmissionSource=continuation ? previous.initialA : branch.result;
                interaction.ownerCommandReservedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;
                fprintf(stderr,"CJGUI_OWNER_COMMAND_DEQUEUE mono_ns=%llu sequence=%llu previous=%llu owner_tail=%lld installed=%lld original_scene=%llu\n",
                    (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)interaction.inputSequence,
                    (unsigned long long)interaction.inputPreviousSequence,(long long)(continuation ? previous.afterVersion : branch.result.acceptedVersion),
                    (long long)branch.result.acceptedVersion,(unsigned long long)interaction.projectionVersion);
            } else {
                BOOL navigation=interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE;
                CJGuiInternalComposableSceneNode *accepted=CjguiCaretPrefixNodeInAcceptedScene(ctx,branch.result,navigation);
                if(!accepted) {
                    if (interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
                        !CjguiResidentCaretSnapshotIsActual(ctx,branch.result)) {
                        CjguiRejectCaretInputBranch(ctx,branch,"accepted_node_not_same_installed_source");
                        return CJGUI_INTERNAL_RENDERER_OK;
                    }
                    interaction.residentCaretSource=branch.result;
                } else {
                    interaction.nodeId=accepted.node.nodeId;interaction.resourceId=accepted.node.resourceId;
                    // The retained node proves the actual owner. Route this
                    // event in the current scene without changing its original receipt.
                    interaction.nodeKind=accepted.node.nodeKind;interaction.projectionVersion=ctx.composableSceneVersion;
                    interaction.recordIndex=(uint32_t)accepted.index;
                }
            }
            ctx.activeCaretNavigation=interaction;
        }
#ifdef CJGUI_INTERNAL_TESTING
        if (CjguiTestActualPairSecondAtHead(ctx)) {
            if (!ctx.testActivationPairReleased) {
                ctx.testActivationPairHoldHits += 1;
                if (ctx.testActivationPairHoldHits == 1)
                    fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=second_held generation=%llu nonce=%llu origin=%llu accepted=%llu turn=%llu tid=%llu mono_ns=%llu request=%llu head_original=1\n",
                        (unsigned long long)ctx.sessionGeneration,
                        (unsigned long long)interaction.activationPrefix.nonce,
                        (unsigned long long)interaction.activationPrefix.sceneVersion,
                        (unsigned long long)ctx.composableSceneVersion,
                        (unsigned long long)CjguiOwnerTraceCurrentTurn(),
                        (unsigned long long)CjguiCurrentNativeThreadId(),
                        (unsigned long long)CjguiOwnerTraceNanoseconds(),
                        (unsigned long long)ctx.testActivationPairTicketRequest);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            ctx.testActivationPairSecondDequeues += 1;
            fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=second_dequeue generation=%llu nonce=%llu origin=%llu accepted=%llu count=%llu turn=%llu tid=%llu mono_ns=%llu request=%llu\n",
                (unsigned long long)ctx.sessionGeneration,
                (unsigned long long)interaction.activationPrefix.nonce,
                (unsigned long long)interaction.activationPrefix.sceneVersion,
                (unsigned long long)ctx.composableSceneVersion,
                (unsigned long long)ctx.testActivationPairSecondDequeues,
                (unsigned long long)CjguiOwnerTraceCurrentTurn(),
                (unsigned long long)CjguiCurrentNativeThreadId(),
                (unsigned long long)CjguiOwnerTraceNanoseconds(),
                (unsigned long long)ctx.testActivationPairTicketRequest);
        }
#endif
        ctx.pumpedActivationPrefix = interaction.activationPrefix;
        ctx.pumpedCommandSource=interaction.commandSource;
        if (interaction.commandSource.isValid) ctx.pumpedCommandInteraction=interaction;
        CJGuiInternalQueuedInteraction *oldComposition=ctx.pumpedSourceCompositionCommit;
        if(oldComposition && oldComposition.sourceCompositionCommit.valid && !oldComposition.sourceCompositionCommit.handoff &&
            !oldComposition.sourceCompositionCommit.ready)
            CjguiRetireSourceCompositionCommit(ctx,oldComposition.sourceCompositionCommit,"source_composition_commit_not_adopted");
        ctx.pumpedSourceCompositionCommit=interaction.sourceCompositionCommit ? interaction : nil;
        if(interaction.pointerStreamPhase && interaction.kind==interaction.pointerStreamPhase)
            ctx.pumpedPointerInteraction=interaction;
        CjguiPublishMainPumpedPointerCoordinateLifetime(ctx, interaction);
        CjguiPublishMainPumpedPointerStream(ctx, interaction);
        CjguiPublishMainPumpedInputProvenance(ctx, interaction);
        if (ctx.inputDequeueSerial!=UINT64_MAX) ctx.inputDequeueSerial++;
        if (outTrace && interaction.inputTrace.rawId &&
            interaction.inputTrace.sourceSession == ctx.rendererSessionToken &&
            interaction.inputTrace.sourceGeneration == ctx.sessionGeneration &&
            ctx.inputDequeueSerial != UINT64_MAX) {
            *outTrace = interaction.inputTrace;
            outTrace->dequeueSerial = ctx.inputDequeueSerial;
            outTrace->dequeueNs = CjguiOwnerTraceNanoseconds();
            outTrace->pumpPath = 1;
        }
        if(interaction==ctx.modalExitInput.interaction) {
            ctx.modalExitInput.dequeued=YES;ctx.modalExitInput.dequeueSerial=ctx.inputDequeueSerial;
        }
        if (CjguiOwnerPhaseTraceEnabled()) CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
            session,CjguiOwnerTraceCurrentTurnSequential(),ctx.inputDequeueSerial,interaction.nodeId,
            ctx.sessionGeneration,CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION,interaction.kind);
        if (ctx.physicalProducerDepth) ctx.physicalProducerContaminated=YES;
        [ctx.pendingInteractions removeObjectAtIndex:0];
        if (interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED &&
            (interaction.installedRangeIntent || interaction.installedRangeOwnedInvalid))
            ctx.pumpedInstalledRangeInteraction = interaction;
        outEvent->kind = interaction.kind;
        outEvent->recordIndex = interaction.recordIndex;
        outEvent->selectionStart = interaction.selectionStart;
        outEvent->selectionEnd = interaction.selectionEnd;
        outEvent->nodeId = interaction.nodeId;
        outEvent->projectionVersion = interaction.projectionVersion;
        outEvent->resourceId = interaction.resourceId;
        outEvent->nodeKind = interaction.nodeKind;
        outEvent->pointerX = interaction.pointerX;
        outEvent->pointerY = interaction.pointerY;
        if (interaction.hasPrecisePointer) {
            ctx.pumpedPointerGeometry = (CjguiInternalRendererPointerEventGeometry){
                .present = 1, .kind = interaction.kind, .nodeId = interaction.nodeId,
                .projectionVersion = interaction.projectionVersion,
                .resourceId = interaction.resourceId, .nodeKind = interaction.nodeKind,
                .x = interaction.precisePointerX, .y = interaction.precisePointerY,
                .translateX = interaction.pointerTranslateX,
                .translateY = interaction.pointerTranslateY,
            };
        }
        outEvent->modifierFlags = interaction.modifierFlags;
        outEvent->compositionPhase = interaction.compositionPhase;
        outEvent->replacementStart16 = interaction.replacementStart16;
        outEvent->replacementLength16 = interaction.replacementLength16;
        outEvent->markedStart16 = interaction.markedStart16;
        outEvent->markedLength16 = interaction.markedLength16;
        outEvent->compositionId = interaction.compositionId;
        outEvent->bindingEpoch = interaction.bindingEpoch;
        outEvent->dataTransferEventId = interaction.dataTransferEventId;
        if (traceImePump) {
            fprintf(stderr, "CJGUI_IME_PUMP_INTENT kind=%u session=%llu node=%llu "
                "projection=%llu accepted=%llu selection=%u:%u pending=%lu\n",
                interaction.kind, (unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)interaction.nodeId, (unsigned long long)interaction.projectionVersion,
                (unsigned long long)ctx.composableSceneVersion, interaction.selectionStart,
                interaction.selectionEnd, (unsigned long)ctx.pendingInteractions.count);
        }
        CJGuiInternalTransferDeliveryIdentity *delivery = interaction.transferDeliveryIdentity;
        if (interaction.dataTransferEventId > 0 && delivery && delivery.firstDeliveryOrdinal == 0 &&
            ctx.nextTransferDeliveryOrdinal < UINT64_MAX) {
            delivery.firstDeliveryOrdinal = ++ctx.nextTransferDeliveryOrdinal;
        }
        ctx.pumpedTransferDeliveryOrdinal = delivery.firstDeliveryOrdinal;
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testComposableLastPumpedKind = interaction.kind;
        ctx.testComposableLastPumpedNodeId = interaction.nodeId;
        ctx.testComposableLastPumpedProjectionVersion = interaction.projectionVersion;
#endif
        ctx.pumpedFormText = interaction.formText ?: @"";
        ctx.pumpedFormTextUtf8 = CjguiStableUtf8CString(ctx.pumpedFormText);
        ctx.pumpedDataTransferFormat = interaction.dataTransferFormat ?: @"";
        ctx.pumpedDataTransferBytes = interaction.dataTransferBytes;
        ctx.pumpedDataTransferEventId = interaction.dataTransferEventId;
        ctx.pumpedDataTransferBindingEpoch = interaction.bindingEpoch;
        ctx.pumpedDataTransferNodeId = interaction.nodeId;
        ctx.pumpedDataTransferFormatUtf8 = CjguiStableUtf8CString(ctx.pumpedDataTransferFormat);
        ctx.pumpedDataTransferSourceKind = interaction.dataTransferSourceKind ?: @"";
        ctx.pumpedDataTransferSourceKindUtf8 = CjguiStableUtf8CString(ctx.pumpedDataTransferSourceKind);
        ctx.pumpedDataTransferSourceIdentity = interaction.dataTransferSourceIdentity ?: @"";
        ctx.pumpedDataTransferSourceIdentityUtf8 = CjguiStableUtf8CString(ctx.pumpedDataTransferSourceIdentity);
        ctx.pumpedDataTransferSourceId = interaction.dataTransferSourceId;
        ctx.pumpedDataTransferExpectedOwnerVersion = interaction.expectedOwnerVersion;
    } else if (outEvent && ctx.pendingInputQueueFullNotice) {
        ctx.pumpedTransferDeliveryOrdinal = 0;
        ctx.pumpedDataTransferBytes = nil;
        ctx.pumpedDataTransferEventId = 0;
        ctx.pendingInputQueueFullNotice = NO;
        ctx.pumpedFormText = @"";
        ctx.pumpedFormTextUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferFormat = @"";
        ctx.pumpedDataTransferFormatUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceKind = @"";
        ctx.pumpedDataTransferSourceKindUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceIdentity = @"";
        ctx.pumpedDataTransferSourceIdentityUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceId = -1;
        outEvent->kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_INPUT_QUEUE_FULL;
    } else if (outEvent && ctx.closeRequested) {
        ctx.pumpedDataTransferBytes = nil;
        ctx.pumpedDataTransferEventId = 0;
        ctx.pumpedFormText = @"";
        ctx.pumpedFormTextUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferFormat = @"";
        ctx.pumpedDataTransferFormatUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceKind = @"";
        ctx.pumpedDataTransferSourceKindUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceIdentity = @"";
        ctx.pumpedDataTransferSourceIdentityUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceId = -1;
        outEvent->kind = CJGUI_INTERNAL_RENDERER_EVENT_CLOSE_REQUESTED;
    } else if (outEvent) {
        ctx.pumpedDataTransferBytes = nil;
        ctx.pumpedDataTransferEventId = 0;
        ctx.pumpedFormText = @"";
        ctx.pumpedFormTextUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferFormat = @"";
        ctx.pumpedDataTransferFormatUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceKind = @"";
        ctx.pumpedDataTransferSourceKindUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceIdentity = @"";
        ctx.pumpedDataTransferSourceIdentityUtf8 = CjguiStableUtf8CString(@"");
        ctx.pumpedDataTransferSourceId = -1;
    }

    if (outEvent) CjguiPublishPumpedFormText(ctx);

    if (!gCjguiOwnerPumpServicingAsyncTicket) {
        CjguiPublishConsumedCommandSource(session,ctx.pumpedCommandSource);
        uint64_t pointerGeneration = 0;
        uint64_t pointerCoordinateEpoch = 0;
        int hasPointerLifetime = cjgui_internal_renderer_main_pumped_pointer_coordinate_lifetime(
            session, &pointerGeneration, &pointerCoordinateEpoch);
        if (outEvent && outEvent->kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            hasPointerLifetime && pointerGeneration != 0 && pointerCoordinateEpoch != 0) {
            cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(
                session, pointerGeneration, pointerCoordinateEpoch);
        }
        CjguiClearMainPumpedPointerCoordinateLifetime(ctx);
        uint64_t streamGeneration = 0;
        uint64_t streamBindingEpoch = 0;
        uint64_t streamFirst = 0;
        uint64_t streamLast = 0;
        uint64_t streamPrevious = 0;
        uint32_t streamPhase = 0;
        int hasPointerStream = cjgui_internal_renderer_main_pumped_pointer_fifo(session,
            &streamGeneration, &streamBindingEpoch, &streamFirst, &streamLast,
            &streamPrevious, &streamPhase);
        if (outEvent && outEvent->kind == streamPhase &&
            outEvent->kind >= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN &&
            outEvent->kind <= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL &&
            hasPointerStream && streamGeneration != 0 && streamBindingEpoch != 0) {
            cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(session,
                streamGeneration, streamBindingEpoch, streamFirst, streamLast,
                streamPrevious, streamPhase);
        } else {
            cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(session, 0, 0, 0, 0, 0, 0);
        }
        if (outEvent && outEvent->kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE &&
            ctx.pumpedPointerGeometry.present == 1 &&
            ctx.pumpedPointerGeometry.kind == outEvent->kind) {
            CjguiPublishOwnerConsumedPointerGeometry(session, ctx.sessionGeneration,
                CjguiCurrentNativeThreadId(), ctx.pumpedPointerGeometry);
        } else {
            CjguiClearOwnerConsumedPointerGeometry(session);
        }
        CjguiClearMainPumpedPointerStream(ctx);
        uint64_t inputGeneration = 0;
        uint64_t inputSequence = 0;
        uint64_t inputPreviousSequence = 0;
        uint32_t inputEventKind = 0;
        int hasInput = cjgui_internal_renderer_main_pumped_input_provenance(session,
            &inputGeneration, &inputSequence, &inputPreviousSequence, &inputEventKind);
        if (outEvent && outEvent->kind == inputEventKind && inputEventKind != 0 && hasInput &&
            inputGeneration == ctx.sessionGeneration && inputSequence != 0) {
            cjgui_internal_renderer_publish_owner_consumed_input_provenance(session,
                inputGeneration, inputSequence, inputPreviousSequence, inputEventKind);
        }
        CjguiClearMainPumpedInputProvenance(ctx);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_pumped_pointer_geometry(uint64_t session,
    CjguiInternalRendererPointerEventGeometry *outGeometry) {
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outGeometry = (CjguiInternalRendererPointerEventGeometry){0};
    if (!CjguiIsMainThread()) {
        if (!session || session > kCjguiSessionCapacity ||
            !atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session - 1],
                memory_order_acquire)) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        (void)CjguiReadOwnerConsumedPointerGeometry(session, outGeometry);
        if (!atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session - 1],
                memory_order_acquire)) {
            *outGeometry = (CjguiInternalRendererPointerEventGeometry){0};
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outGeometry = ctx.pumpedPointerGeometry;
    return CJGUI_INTERNAL_RENDERER_OK;
}
