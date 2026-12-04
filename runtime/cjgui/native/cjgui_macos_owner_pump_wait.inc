// Wait and service policies for the owner pump.

static BOOL CjguiOwnerPumpHasLiveReadyWorkLocked(void) {
    if (CjguiDocumentOpenPendingLocked()) return YES;
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CjguiFileChoiceSlot *choice = &gCjguiFileChoices[index];
        if (choice->request && choice->status != CJGUI_FILE_CHOICE_PENDING &&
            choice->generation == CjguiOwnerPumpLiveSessionGeneration(index + 1)) return YES;
        CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
        if (ticket->state != CjguiOwnerPumpTicketReady ||
            ticket->status != CJGUI_INTERNAL_RENDERER_OK ||
            ticket->event.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE ||
            ticket->session != index + 1 || ticket->sessionGeneration == 0 ||
            CjguiOwnerPumpLiveSessionGeneration(ticket->session) != ticket->sessionGeneration) {
            continue;
        }
        return YES;
    }
    return NO;
}

static int32_t CjguiOwnerWaitForWork(uint64_t observedRevision,
    uint64_t absoluteDeadlineNs, uint64_t *outIdleWaitNs, uint64_t maxWaitNs) {
    if (outIdleWaitNs) *outIdleWaitNs = 0;
    BOOL traceWait = CjguiOwnerWaitTraceEnabled();
    uint64_t ownerSession = 0, ownerTurn = UINT64_MAX, ownerGeneration = UINT64_MAX;
    uint64_t ownerThreadId = UINT64_MAX;
    BOOL trackedWait = NO;
    if (CjguiIsMainThread()) {
        if (traceWait) {
            uint64_t entryNs = CjguiOwnerTraceNanoseconds();
            uint64_t waitId = CjguiOwnerWaitTraceBegin(absoluteDeadlineNs, entryNs, observedRevision,
                entryNs, &ownerSession, &ownerTurn, &ownerGeneration, &ownerThreadId, &trackedWait);
            CjguiOwnerWaitTraceFinish(waitId, trackedWait, CjguiOwnerWaitExitMainThread,
                CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD, observedRevision, entryNs,
                ownerSession, ownerTurn, ownerGeneration, ownerThreadId);
        }
        return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    }

    uint64_t nowNs = CjguiOwnerTraceNanoseconds();
    uint64_t maximumDeadlineNs = nowNs > UINT64_MAX - maxWaitNs
        ? UINT64_MAX : nowNs + maxWaitNs;
    uint64_t deadlineNs = absoluteDeadlineNs < maximumDeadlineNs
        ? absoluteDeadlineNs : maximumDeadlineNs;
    uint64_t waitId = CjguiOwnerWaitTraceBegin(absoluteDeadlineNs, deadlineNs, observedRevision,
        nowNs, &ownerSession, &ownerTurn, &ownerGeneration, &ownerThreadId, &trackedWait);
    mach_timebase_info_data_t timebase = {0};
    if (outIdleWaitNs) mach_timebase_info(&timebase);

    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    uint64_t entryRevision = gCjguiOwnerPumpGlobalWorkRevision;
    if (waitId) {
        BOOL entryReady = CjguiOwnerPumpHasLiveReadyWorkLocked();
        uint64_t entryObservedNs = CjguiOwnerTraceNanoseconds();
        CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_ENTRY_STATE, waitId,
            entryReady ? 1u : 0u, entryRevision, entryObservedNs, ownerSession, ownerTurn,
            ownerGeneration, ownerThreadId);
    }
    for (;;) {
        uint64_t currentRevision = gCjguiOwnerPumpGlobalWorkRevision;
        BOOL readyEvent = currentRevision == observedRevision
            ? CjguiOwnerPumpHasLiveReadyWorkLocked() : NO;
        uint64_t exitReason = currentRevision != observedRevision
            ? CjguiOwnerWaitExitRevisionChanged
            : (readyEvent ? CjguiOwnerWaitExitReadyEvent : 0);
        if (exitReason) {
            uint64_t exitNs = waitId ? CjguiOwnerTraceNanoseconds() : 0;
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            CjguiOwnerWaitTraceFinish(waitId, trackedWait, (uint32_t)exitReason,
                CJGUI_INTERNAL_RENDERER_OK, currentRevision, exitNs,
                ownerSession, ownerTurn, ownerGeneration, ownerThreadId);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        nowNs = CjguiOwnerTraceNanoseconds();
        if (nowNs >= deadlineNs) {
            currentRevision = gCjguiOwnerPumpGlobalWorkRevision;
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            CjguiOwnerWaitTraceFinish(waitId, trackedWait, CjguiOwnerWaitExitDeadline,
                CJGUI_INTERNAL_RENDERER_OK, currentRevision, nowNs,
                ownerSession, ownerTurn, ownerGeneration, ownerThreadId);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        uint64_t remainingNs = deadlineNs - nowNs;
        struct timespec delay = {
            .tv_sec = (time_t)(remainingNs / UINT64_C(1000000000)),
            .tv_nsec = (long)(remainingNs % UINT64_C(1000000000)),
        };
        uint64_t waitStartedNs = nowNs;
        if (waitId) {
            CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_COND_BEGIN, waitId, 0,
                remainingNs, waitStartedNs, ownerSession, ownerTurn, ownerGeneration, ownerThreadId);
        }
        uint64_t waitStartedTicks = mach_absolute_time();
#ifdef CJGUI_OWNER_PUMP_TESTING
        CjguiOwnerPumpTestWaitEntryPoint();
#endif
#ifdef CJGUI_INTERNAL_TESTING
        // Deterministic resource completion at the actual existing wait seam;
        // no new event pump, production timer or synthetic business input.
        CjguiTestOpenDrawableGateAtOwnerWait();
#endif
        int waitResult = deadlineNs == UINT64_MAX
            ? pthread_cond_wait(&gCjguiOwnerPumpTicketCondition, &gCjguiOwnerPumpTicketLock)
            : pthread_cond_timedwait_relative_np(
                &gCjguiOwnerPumpTicketCondition, &gCjguiOwnerPumpTicketLock, &delay);
        uint64_t waitEndedTicks = mach_absolute_time();
        uint64_t waitEndedNs = waitId ? CjguiOwnerTraceNanoseconds() : 0;
        if (waitId) {
            uint64_t returnRevision = gCjguiOwnerPumpGlobalWorkRevision;
            CjguiOwnerWaitTraceEmit(CJGUI_OWNER_PHASE_OWNER_WAIT_COND_RETURN, waitId,
                (uint32_t)waitResult, returnRevision, waitEndedNs, ownerSession, ownerTurn,
                ownerGeneration, ownerThreadId);
        }
        if (outIdleWaitNs) {
            uint64_t durationNs = (uint64_t)(((__uint128_t)(waitEndedTicks - waitStartedTicks) *
                timebase.numer) / MAX((uint32_t)1, timebase.denom));
            *outIdleWaitNs = *outIdleWaitNs > UINT64_MAX - durationNs
                ? UINT64_MAX : *outIdleWaitNs + durationNs;
        }
        if (waitResult != 0 && waitResult != ETIMEDOUT && waitResult != EINTR) {
            currentRevision = gCjguiOwnerPumpGlobalWorkRevision;
            pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
            CjguiOwnerWaitTraceFinish(waitId, trackedWait, CjguiOwnerWaitExitError,
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, currentRevision,
                waitEndedNs, ownerSession,
                ownerTurn, ownerGeneration, ownerThreadId);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }
}

int32_t cjgui_internal_renderer_owner_wait_work(uint64_t observedRevision,
    uint64_t absoluteDeadlineNs, uint64_t *outIdleWaitNs) {
    // Existing budgeted callers retain their original 16ms maximum.
    return CjguiOwnerWaitForWork(observedRevision, absoluteDeadlineNs,
        outIdleWaitNs, UINT64_C(16000000));
}

uint32_t cjgui_internal_renderer_owner_idle_wait_support_version(void) { return 1; }

int32_t cjgui_internal_renderer_owner_wait_idle_work(uint64_t observedRevision,
    uint64_t absoluteDeadlineNs, uint64_t *outIdleWaitNs) {
    // Normal event-driven consumers supply their real deadline, or UINT64_MAX
    // when there is none. The same revision predicate prevents lost wakeups;
    // this holds only scalar static state, never a window or callback pointer.
    return CjguiOwnerWaitForWork(observedRevision, absoluteDeadlineNs,
        outIdleWaitNs, UINT64_MAX);
}

uint32_t cjgui_internal_renderer_owner_pump_has_unconsumed_input(uint64_t session) {
    NSUInteger index = CjguiOwnerPumpTicketIndex(session);
    uint64_t generation = CjguiOwnerPumpLiveSessionGeneration(session);
    if (index == NSNotFound || generation == 0) return 0;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
    BOOL held = ticket->session == session && ticket->sessionGeneration == generation &&
        ((ticket->state == CjguiOwnerPumpTicketPending && ticket->wantsEvent) ||
         (ticket->state == CjguiOwnerPumpTicketReady &&
          ticket->event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE));
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return held ? 1u : 0u;
}

// Atomic refresh-gate claim. The gate must decide whether the acquisition
// blocks and record the demand under one ticket lock; a separate query then
// record would let a publication land between them and bump the same empty
// completion twice. Status: 0 open, 1 pending acquisition (demand recorded
// when demanded), 2 ready real event (owner still owns FIFO delivery),
// 3 ready empty completion (gate is already open, no second notification).
uint32_t cjgui_internal_renderer_owner_pump_claim_refresh_demand(uint64_t session,
                                                                uint32_t demanded) {
    NSUInteger index = CjguiOwnerPumpTicketIndex(session);
    uint64_t generation = CjguiOwnerPumpLiveSessionGeneration(session);
    if (index == NSNotFound || generation == 0) return 0;
    uint32_t claim = 0;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
    if (ticket->session == session && ticket->sessionGeneration == generation) {
        if (ticket->state == CjguiOwnerPumpTicketPending && ticket->wantsEvent) {
            if (demanded) ticket->refreshDemandNoted = YES;
            claim = 1;
        } else if (ticket->state == CjguiOwnerPumpTicketReady &&
            ticket->event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE) {
            claim = 2;
        } else if (ticket->state == CjguiOwnerPumpTicketReady) {
            claim = 3;
        }
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return claim;
}

static void CjguiTraceSelectionActivationMember(CJGuiInternalSession *ctx,uint64_t transferId,
    const char *place,uint32_t kind,uint64_t scene,uint64_t node,uint64_t press,
    CjguiInternalActivationPrefix prefix) {
    fprintf(stderr,"CJGUI_ORIGINAL_ACTIVATION_ORDER mono_ns=%llu place=%s session=%llu generation=%llu "
        "transfer=%llu actual_scene=%llu actual_binding=%llu kind=%u node=%llu scene=%llu "
        "press=%llu nonce=%llu member=%u:%u member_kind=%u prefix_generation=%llu prefix_binding=%llu\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(),place,(unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)transferId,
        (unsigned long long)ctx.composableSceneVersion,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
        kind,(unsigned long long)node,(unsigned long long)scene,(unsigned long long)press,
        (unsigned long long)prefix.nonce,prefix.ordinal,prefix.memberCount,prefix.memberKind,
        (unsigned long long)prefix.sessionGeneration,(unsigned long long)prefix.bindingEpoch);
}

static void CjguiTraceSelectionActivationOrdering(CJGuiInternalSession *ctx,uint64_t transferId) {
    static uint32_t samples=0;
    if (!getenv("CJGUI_ORIGINAL_ACTIVATION_ORDER_TRACE") || samples++>=128) return;
    NSUInteger index=CjguiOwnerPumpTicketIndex(ctx.rendererSessionToken);
    CjguiInternalRendererEvent ready={0};
    CjguiInternalActivationPrefix prefix={0};
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    if (index!=NSNotFound) {
        CjguiOwnerPumpTicket *ticket=&gCjguiOwnerPumpTickets[index];
        if (ticket->session==ctx.rendererSessionToken && ticket->sessionGeneration==ctx.sessionGeneration &&
            ticket->state==CjguiOwnerPumpTicketReady) {
            ready=ticket->event;
            prefix=ticket->activationPrefix;
        }
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    CjguiTraceSelectionActivationMember(ctx,transferId,"ready",ready.kind,ready.projectionVersion,
        ready.nodeId,ready.bindingEpoch,prefix);
    NSUInteger count=0;
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        CjguiTraceSelectionActivationMember(ctx,transferId,"fifo",queued.kind,queued.projectionVersion,
            queued.nodeId,queued.bindingEpoch,queued.activationPrefix);
        if (++count==8) break;
    }
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_pointer_presentation_projection(
    uint64_t session, uint64_t window, uint64_t composition, uint64_t binding, uint64_t node,
    int64_t resource, uint32_t kind, int64_t seq, int64_t ticket, int64_t context, int64_t version,
    int64_t mirror, int64_t revision, int64_t anchor, int64_t focus, uint64_t terminalScene,
    uint64_t preparation, uint64_t baseScene, uint64_t scene) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPreparedFrameResourceProof *proof = ctx.stagedFrameResourceProof;
        CjguiPointerPresentationEpisode *episode = ctx.pointerPresentationEpisode;
        if (!proof || !preparation || proof.preparationId != preparation || proof.sceneVersion != scene ||
            proof.sessionToken != session || proof.sessionGeneration != ctx.sessionGeneration ||
            proof.view != ctx.view || scene != ctx.stagedComposableSceneVersion || baseScene != ctx.composableSceneVersion ||
            scene <= baseScene || ctx.destroyed || ctx.closeRequested || !ctx.window.isKeyWindow ||
            ctx.ownedTextSessionBindingEpoch != binding || episode.presentationReady || episode.presentationRefused ||
            !CjguiPointerPresentationIdentity(ctx,episode,window,composition,binding,node,resource,kind) ||
            episode.presentationTerminal.projectionVersion != terminalScene ||
            !CjguiPointerPresentationDecisionMatches(episode,seq,ticket,context,version,mirror,revision,anchor,focus) ||
            (proof.pointerPresentationCommit && proof.pointerPresentationCommit != episode))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        proof.pointerPresentationCommit = episode;
        proof.pointerPresentationBaseScene = baseScene;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiOriginalInputWaitsForPresentationProjection(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *head, CjguiPreparedFrameResourceProof *proof) {
    CjguiPointerPresentationEpisode *episode = proof.pointerPresentationCommit;
    CjguiOriginalCommandKey *input = head.originalCommandKey;
    if (!episode.presentationAccepted || input.presentationEpisode != episode || ctx.selectionTransferCapsule ||
        episode.presentationTerminal.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        proof.view != ctx.view || proof.sessionToken != ctx.rendererSessionToken ||
        proof.sessionGeneration != ctx.sessionGeneration || proof.sceneVersion != ctx.stagedComposableSceneVersion ||
        ctx.composableSceneVersion != (ctx.composableScenePublishInProgress ? proof.sceneVersion : proof.pointerPresentationBaseScene))
        return NO;
    return head.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE && CjguiOriginalKeyAwaitsPresentationCommit(ctx,input);
}

static CjguiPresentInputDisposition CjguiPresentInputDispositionForProjectionOnMain(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate,CjguiPreparedFrameResourceProof *proof) {
    if (!ctx || !CjguiIsMainThread()) return CjguiPresentConflictedInput;
    // A request has no event identity. Only a Ready result removed from the
    // actual FIFO is held by the ticket; it must reach the owner unchanged.
    NSUInteger index=CjguiOwnerPumpTicketIndex(ctx.rendererSessionToken);
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL ready=index!=NSNotFound && gCjguiOwnerPumpTickets[index].session==ctx.rendererSessionToken &&
        gCjguiOwnerPumpTickets[index].sessionGeneration==ctx.sessionGeneration &&
        gCjguiOwnerPumpTickets[index].state==CjguiOwnerPumpTicketReady &&
        gCjguiOwnerPumpTickets[index].event.kind!=CJGUI_INTERNAL_RENDERER_EVENT_NONE;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (ready) return CjguiPresentDispatchOriginalA;
    CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
    if (!head) return CjguiPresentNoActualInput;
    // Only un-interpreted successors of THIS accepted exit may wait across
    // its installation. Earlier input and independent scope events still win.
    CjguiModalExitInput *exit=ctx.modalExitInput;
    if(!exit.menuVisualSelection && exit.exits && !exit.ready && exit.request &&
        !exit.refusalReason && ctx.stagedModalReturn &&
        ctx.stagedModalReturn->words[0]==exit.request) {
        BOOL only=YES;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
            if(q.originalCommandKey.dependency!=CjguiOriginalKeyModalExit || q.originalCommandKey.modalExit!=exit ||
                q.originalCommandKey.phase!=0) {only=NO;break;}
        if(only)return CjguiPresentSuccessorWaitingThisB;
    }
    // A confirmed owner receipt already authorizes this original successor.
    // Drain it on its captured A before B replaces the declaration/binding;
    // only input that still needs an installation waits for this B.
    if (CjguiInteractionHasOwnerReceiptPolicy(head) && CjguiOwnerCommandSourceMatches(ctx,head))
        return CjguiPresentDispatchOriginalA;
    if (CjguiQueuedInputWaitsForThisB(ctx,head,candidate)) return CjguiPresentSuccessorWaitingThisB;
    if (CjguiOriginalInputWaitsForPresentationProjection(ctx,head,proof)) {
        if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
            fprintf(stderr,"CJGUI_POINTER_PRESENTATION_CUSTODY phase=%s preparation=%llu scene=%llu ticket=%lld mono_ns=%llu\n",
                ctx.composableScenePublishInProgress ? "map_frame" : "map_scene",
                (unsigned long long)proof.preparationId, (unsigned long long)proof.sceneVersion,
                (long long)proof.pointerPresentationCommit.presentationTicket, (unsigned long long)CjguiOwnerTraceNanoseconds());
        }
        return CjguiPresentSuccessorWaitingThisB;
    }
    if ((head.ownerHandoff.valid && !head.ownerHandoff.completed) ||
        (head.afterCaretTextInput.ownerHandoff.valid && !head.afterCaretTextInput.ownerHandoff.completed) ||
        (head.caretInputBranch && ctx.activeCaretNavigation &&
            CjguiQueuedCaretSuccessorOfInflight(ctx,head))) return CjguiPresentConflictedInput;
    return CjguiPresentDispatchOriginalA;
}

static CjguiPresentInputDisposition CjguiPresentInputDispositionOnMain(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate) {
    return CjguiPresentInputDispositionForProjectionOnMain(ctx,candidate,nil);
}

static const char *CjguiOriginalActivationControlRefusal(CJGuiInternalSession *ctx,
    uint32_t kind,uint64_t nodeId,int64_t resourceId,uint32_t nodeKind,uint64_t scene,
    CjguiInternalActivationPrefix prefix) {
    if (!prefix.nonce) return "nonce";
    if (prefix.sessionGeneration!=ctx.sessionGeneration) return "session_generation";
    if (prefix.sceneVersion!=scene) return "producer_scene";
    if (scene!=ctx.composableSceneVersion) return "accepted_scene";
    if (prefix.bindingEpoch!=ctx.ownedTextSessionBindingEpoch) return "binding_epoch";
    if (prefix.nodeId!=nodeId) return "producer_node";
    if (prefix.resourceId!=resourceId) return "producer_resource";
    if (prefix.nodeKind!=nodeKind) return "producer_node_kind";
    if (prefix.memberKind!=kind || prefix.ordinal==0 || prefix.ordinal>prefix.memberCount)
        return "member";
    if (!CjguiComposableNodeIsPressable(nodeKind)) return "not_pressable";
    if (prefix.secondKind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN) {
        if (kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN &&
            kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS) return "physical_member";
    } else if (prefix.memberCount!=2 || (prefix.secondKind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE &&
        prefix.secondKind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED) ||
        kind!=(prefix.ordinal==1 ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS : prefix.secondKind)) {
        return "accessibility_member";
    }
    const char *targetRefusal="node_missing";
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId!=nodeId) continue;
        if (node.node.resourceId!=resourceId) { targetRefusal="node_resource"; continue; }
        if (node.node.nodeKind!=nodeKind) { targetRefusal="node_kind"; continue; }
        if (node.node.projectionVersion!=scene) { targetRefusal="node_scene"; continue; }
        if (!node.node.isInteractive) return "node_disabled";
        if (node.node.isReadOnly) return "node_readonly";
        return NULL;
    }
    return targetRefusal;
}

static BOOL CjguiOriginalActivationPrecedesIndependentSelection(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate) {
    static uint32_t traceCount=0;
    BOOL trace=getenv("CJGUI_ORIGINAL_ACTIVATION_ORDER_TRACE") && traceCount++<128;
    BOOL key=ctx.window.isKeyWindow;
    int disposition=key ? CjguiPresentInputDispositionOnMain(ctx,candidate) : -1;
    if (trace)
        fprintf(stderr,"CJGUI_INDEPENDENT_ACTIVATION_GATE mono_ns=%llu transfer=%llu session=%llu "
            "generation=%llu scene=%llu binding=%llu key=%d actual_window=%ld key_window=%ld disposition=%d\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)candidate.transferId,
            (unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,
            (unsigned long long)ctx.composableSceneVersion,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
            key,(long)ctx.window.windowNumber,(long)NSApp.keyWindow.windowNumber,disposition);
    if (disposition!=CjguiPresentDispatchOriginalA) return NO;
    NSUInteger index=CjguiOwnerPumpTicketIndex(ctx.rendererSessionToken);
    CjguiInternalRendererEvent event={0};
    CjguiInternalActivationPrefix prefix={0};
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    if (index!=NSNotFound) {
        CjguiOwnerPumpTicket *ticket=&gCjguiOwnerPumpTickets[index];
        if (ticket->session==ctx.rendererSessionToken && ticket->sessionGeneration==ctx.sessionGeneration &&
            ticket->state==CjguiOwnerPumpTicketReady) {
            event=ticket->event;
            prefix=ticket->activationPrefix;
        }
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    const char *refusal=CjguiOriginalActivationControlRefusal(ctx,event.kind,event.nodeId,
        event.resourceId,event.nodeKind,event.projectionVersion,prefix);
    if (trace && event.kind)
        fprintf(stderr,"CJGUI_INDEPENDENT_ACTIVATION_MEMBER transfer=%llu place=ready raw_kind=%u "
            "node=%llu resource=%lld node_kind=%u prefix_terminal=%u decision=%s\n",
            (unsigned long long)candidate.transferId,event.kind,(unsigned long long)event.nodeId,
            (long long)event.resourceId,event.nodeKind,prefix.secondKind,refusal ?: "matched");
    if (!refusal) return YES;
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        refusal=CjguiOriginalActivationControlRefusal(ctx,queued.kind,queued.nodeId,
            queued.resourceId,queued.nodeKind,queued.projectionVersion,queued.activationPrefix);
        if (trace && queued.activationPrefix.nonce)
            fprintf(stderr,"CJGUI_INDEPENDENT_ACTIVATION_MEMBER transfer=%llu place=fifo raw_kind=%u "
                "node=%llu resource=%lld node_kind=%u prefix_terminal=%u decision=%s\n",
                (unsigned long long)candidate.transferId,queued.kind,(unsigned long long)queued.nodeId,
                (long long)queued.resourceId,queued.nodeKind,queued.activationPrefix.secondKind,refusal ?: "matched");
        if (!refusal) return YES;
    }
    return NO;
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_consumed_command_source(
    uint64_t session,CjguiInternalCommandSource *outSource) {
    if (!outSource) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSource=(CjguiInternalCommandSource){0};
    if (!session || session>kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiInternalCommandSource origin=gCjguiOwnerConsumedCommandSources[session-1];
    uint64_t ownerThread=gCjguiCommandSourceOwnerThreads[session-1],actualThread=CjguiCurrentNativeThreadId();
    BOOL sameOwner=ownerThread==actualThread;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    static uint32_t traceReadCount=0;
    if(getenv("CJGUI_COMMAND_ORIGIN_TRACE") && traceReadCount++<128)
        fprintf(stderr,"CJGUI_COMMAND_ORIGIN_READ mono_ns=%llu serial=%llu owner_tid=%llu actual_tid=%llu same_owner=%d original_valid=%u phase=entry\n",(unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)origin.originSerial,(unsigned long long)ownerThread,(unsigned long long)actualThread,sameOwner,origin.isValid);
    if (!sameOwner || !origin.isValid) return CJGUI_INTERNAL_RENDERER_OK;
    __block CjguiInternalCommandSource result=origin;result.isValid=0;
    CjguiInternalRendererStatus status=CjguiInstalledRangeRunOnMainNamed(session,__func__,
        ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
            CJGuiInternalQueuedInteraction *queued=ctx.pumpedCommandInteraction;
            CjguiInternalCommandSource original=queued.commandSource;
            if(!queued) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","_queued",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(original.originSerial!=origin.originSerial) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","original_originSerial_origin_originSerial",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(original.sessionGeneration!=origin.sessionGeneration) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","original_sessionGeneration_origin_sessionGeneration",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(origin.sessionGeneration!=ctx.sessionGeneration) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","origin_sessionGeneration_ctx_sessionGeneration",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(original.capturedScene!=origin.capturedScene) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","original_capturedScene_origin_capturedScene",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(original.declarationToken!=origin.declarationToken) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","original_declarationToken_origin_declarationToken",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if(original.originEventKind!=origin.originEventKind) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","original_originEventKind_origin_originEventKind",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if((queued.commandSourceWasKeyWindow && NSApp.keyWindow!=ctx.window)) { CjguiCommandSourceDecision(ctx,queued,"getter_outer","_queued_commandSourceWasKeyWindow_NSApp_keyWindow_ctx_window_",NO); return CJGUI_INTERNAL_RENDERER_OK; }
            if (ctx.ownedTextSessionBindingEpoch != origin.bindingEpoch) {
                if (origin.bindingEpoch != 0 &&
                    (origin.originEventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND ||
                     origin.originEventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND)) {
                    result.retirementReason = CJGUI_INTERNAL_COMMAND_SOURCE_DOCUMENT_BINDING_CHANGED;
                }
                CjguiCommandSourceDecision(ctx, queued, "getter_outer",
                    "ctx_ownedTextSessionBindingEpoch_origin_bindingEpoch", NO);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            if (origin.originEventKind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE) {
                CjguiCommandTextContext *command=queued.commandTextContext;
                uint64_t sequence=CjguiOriginalCommandActionSequence(ctx,queued,command);
                BOOL resident=sequence ? CjguiCommandContextOwnsResidentSource(ctx,NO) : NO;
                if (sequence && resident) result.isValid=1;
                CjguiCommandSourceDecision(ctx,queued,"getter_activate",!sequence ? "original_action_sequence" :
                    !resident ? "resident_source" : "matched",result.isValid==1);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            BOOL frozen=CjguiFrozenCommandSourceMatchesActual(ctx,queued);
            BOOL owner=frozen ? NO : CjguiOwnerCommandSourceMatches(ctx,queued);
            if(frozen || owner) result.isValid=1;
            CjguiCommandSourceDecision(ctx,queued,"getter_result",frozen ? "frozen" : owner ? "owner" : "both_refused",result.isValid==1);
            return CJGUI_INTERNAL_RENDERER_OK;
        });
    if (status==CJGUI_INTERNAL_RENDERER_OK) *outSource=result;
    return status;
}

static BOOL CjguiOwnerPumpTicketMatchesLocked(NSUInteger index, uint64_t nonce,
    uint64_t sessionGeneration) {
    CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
    return ticket->state == CjguiOwnerPumpTicketPending && ticket->nonce == nonce &&
        ticket->sessionGeneration == sessionGeneration;
}

#ifdef CJGUI_OWNER_PUMP_TESTING
enum { CJGUI_OWNER_PUMP_TEST_BEFORE_GUARD = 1, CJGUI_OWNER_PUMP_TEST_AFTER_GUARD_READ = 2 };
typedef struct CjguiOwnerPumpTestBarrier {
    pthread_mutex_t lock;
    pthread_cond_t condition;
    uint32_t mode;
    BOOL reached;
    BOOL released;
    uint64_t pauseMonotonicNs;
    uint64_t pauseThreadId;
    uint64_t guardMonotonicNs;
    uint64_t guardThreadId;
    uint64_t liveGeneration;
    uint64_t expectedGeneration;
    BOOL guardRecorded;
    BOOL wouldRetire;
} CjguiOwnerPumpTestBarrier;
static CjguiOwnerPumpTestBarrier gCjguiOwnerPumpTestBarrier = {
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .condition = PTHREAD_COND_INITIALIZER,
};

static uint64_t CjguiOwnerPumpTestMonotonicNs(void) {
    mach_timebase_info_data_t timebase = {0};
    mach_timebase_info(&timebase);
    return (uint64_t)(((__uint128_t)mach_continuous_time() * timebase.numer) /
        MAX((uint32_t)1, timebase.denom));
}

static uint64_t CjguiOwnerPumpTestThreadId(void) {
    uint64_t threadId = 0;
    if (pthread_threadid_np(NULL, &threadId) != 0 || threadId == 0) return 0;
    return threadId;
}

static void CjguiOwnerPumpTestArmBarrier(uint32_t mode) {
    pthread_mutex_lock(&gCjguiOwnerPumpTestBarrier.lock);
    gCjguiOwnerPumpTestBarrier.mode = mode;
    gCjguiOwnerPumpTestBarrier.reached = NO;
    gCjguiOwnerPumpTestBarrier.released = NO;
    gCjguiOwnerPumpTestBarrier.pauseMonotonicNs = 0;
    gCjguiOwnerPumpTestBarrier.pauseThreadId = 0;
    gCjguiOwnerPumpTestBarrier.guardMonotonicNs = 0;
    gCjguiOwnerPumpTestBarrier.guardThreadId = 0;
    gCjguiOwnerPumpTestBarrier.liveGeneration = 0;
    gCjguiOwnerPumpTestBarrier.expectedGeneration = 0;
    gCjguiOwnerPumpTestBarrier.guardRecorded = NO;
    gCjguiOwnerPumpTestBarrier.wouldRetire = NO;
    pthread_mutex_unlock(&gCjguiOwnerPumpTestBarrier.lock);
}

static BOOL CjguiOwnerPumpTestBarrierSnapshot(CjguiOwnerPumpTestBarrier *out) {
    if (!out) return NO;
    pthread_mutex_lock(&gCjguiOwnerPumpTestBarrier.lock);
    out->mode = gCjguiOwnerPumpTestBarrier.mode;
    out->reached = gCjguiOwnerPumpTestBarrier.reached;
    out->released = gCjguiOwnerPumpTestBarrier.released;
    out->pauseMonotonicNs = gCjguiOwnerPumpTestBarrier.pauseMonotonicNs;
    out->pauseThreadId = gCjguiOwnerPumpTestBarrier.pauseThreadId;
    out->guardMonotonicNs = gCjguiOwnerPumpTestBarrier.guardMonotonicNs;
    out->guardThreadId = gCjguiOwnerPumpTestBarrier.guardThreadId;
    out->liveGeneration = gCjguiOwnerPumpTestBarrier.liveGeneration;
    out->expectedGeneration = gCjguiOwnerPumpTestBarrier.expectedGeneration;
    out->guardRecorded = gCjguiOwnerPumpTestBarrier.guardRecorded;
    out->wouldRetire = gCjguiOwnerPumpTestBarrier.wouldRetire;
    pthread_mutex_unlock(&gCjguiOwnerPumpTestBarrier.lock);
    return out->reached;
}

static void CjguiOwnerPumpTestReleaseBarrier(uint32_t mode) {
    pthread_mutex_lock(&gCjguiOwnerPumpTestBarrier.lock);
    if (gCjguiOwnerPumpTestBarrier.mode == mode && gCjguiOwnerPumpTestBarrier.reached) {
        gCjguiOwnerPumpTestBarrier.released = YES;
        pthread_cond_broadcast(&gCjguiOwnerPumpTestBarrier.condition);
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTestBarrier.lock);
}

static void CjguiOwnerPumpTestBarrierPoint(uint32_t mode, uint64_t liveGeneration,
    uint64_t expectedGeneration, BOOL wouldRetire) {
    pthread_mutex_lock(&gCjguiOwnerPumpTestBarrier.lock);
    if (mode == CJGUI_OWNER_PUMP_TEST_AFTER_GUARD_READ) {
        mach_timebase_info_data_t timebase = {0};
        mach_timebase_info(&timebase);
        gCjguiOwnerPumpTestBarrier.guardMonotonicNs = (uint64_t)(
            ((__uint128_t)mach_continuous_time() * timebase.numer) /
            MAX((uint32_t)1, timebase.denom));
        uint64_t threadId = 0;
        if (pthread_threadid_np(NULL, &threadId) != 0 || threadId == 0) threadId = 0;
        gCjguiOwnerPumpTestBarrier.guardThreadId = threadId;
        gCjguiOwnerPumpTestBarrier.liveGeneration = liveGeneration;
        gCjguiOwnerPumpTestBarrier.expectedGeneration = expectedGeneration;
        gCjguiOwnerPumpTestBarrier.guardRecorded = YES;
        gCjguiOwnerPumpTestBarrier.wouldRetire = wouldRetire;
    }
    if (gCjguiOwnerPumpTestBarrier.mode == mode && !gCjguiOwnerPumpTestBarrier.reached) {
        if (mode == CJGUI_OWNER_PUMP_TEST_BEFORE_GUARD) {
            mach_timebase_info_data_t timebase = {0};
            mach_timebase_info(&timebase);
            gCjguiOwnerPumpTestBarrier.pauseMonotonicNs = (uint64_t)(
                ((__uint128_t)mach_continuous_time() * timebase.numer) /
                MAX((uint32_t)1, timebase.denom));
            uint64_t threadId = 0;
            if (pthread_threadid_np(NULL, &threadId) != 0 || threadId == 0) threadId = 0;
            gCjguiOwnerPumpTestBarrier.pauseThreadId = threadId;
        }
        gCjguiOwnerPumpTestBarrier.reached = YES;
        pthread_cond_broadcast(&gCjguiOwnerPumpTestBarrier.condition);
        while (!gCjguiOwnerPumpTestBarrier.released)
            pthread_cond_wait(&gCjguiOwnerPumpTestBarrier.condition,
                &gCjguiOwnerPumpTestBarrier.lock);
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTestBarrier.lock);
}
#endif

static BOOL CjguiOwnerPumpRetireIfSessionChanged(uint64_t session, NSUInteger index,
    uint64_t nonce, uint64_t expectedGeneration) {
#ifdef CJGUI_OWNER_PUMP_TESTING
    CjguiOwnerPumpTestBarrierPoint(CJGUI_OWNER_PUMP_TEST_BEFORE_GUARD, 0,
        expectedGeneration, NO);
#endif
    uint64_t liveGeneration = CjguiOwnerPumpLiveSessionGeneration(session);
    BOOL wouldRetire = expectedGeneration == 0 || liveGeneration != expectedGeneration;
#ifdef CJGUI_OWNER_PUMP_TESTING
    CjguiOwnerPumpTestBarrierPoint(CJGUI_OWNER_PUMP_TEST_AFTER_GUARD_READ, liveGeneration,
        expectedGeneration, wouldRetire);
#endif
    if (!wouldRetire) return NO;
    if (index < kCjguiSessionCapacity && nonce != 0) {
        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        CjguiOwnerPumpTicket *ticket = &gCjguiOwnerPumpTickets[index];
        if (ticket->state != CjguiOwnerPumpTicketEmpty && ticket->session == session &&
            ticket->nonce == nonce && ticket->sessionGeneration == expectedGeneration) {
            memset(ticket, 0, sizeof(*ticket));
            pthread_cond_broadcast(&gCjguiOwnerPumpTicketCondition);
        }
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    }
    return YES;
}

static void CjguiOwnerPumpTraceReturn(uint64_t session, uint64_t turn,
    uint64_t dispatch, uint64_t generation, uint32_t phase) {
    if (dispatch != 0) {
        if (!CjguiOwnerPhaseTraceEnabled()) return;
        CjguiOwnerTraceEndWatch(3, dispatch, UINT64_MAX, session, turn, dispatch, dispatch, generation);
        uint64_t liveGeneration = CjguiOwnerPumpLiveSessionGeneration(session);
        uint64_t consumeGeneration = liveGeneration == generation && liveGeneration != 0
            ? liveGeneration : 0;
        uint64_t consumeTurn = CjguiOwnerTraceCurrentTurn();
        CjguiOwnerTraceAppendAtWithOwnerIdentity(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, dispatch, dispatch, generation, phase, 0, 0, 0,
            consumeTurn, consumeGeneration, YES, UINT64_MAX);
    }
}
