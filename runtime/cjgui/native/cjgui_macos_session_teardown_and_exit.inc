
// ---- ABI: requestClose ----

CjguiInternalRendererStatus
cjgui_internal_renderer_request_close(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_REQUEST_CLOSE, ^{
            status = cjgui_internal_renderer_request_close(session);
        });
        return status;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    NSLog(@"cjgui: post close request: probe");
    if (!ctx.closeRequested) {
        ctx.closeRequested = YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        CjguiCancelDrawableSlot(ctx);
        NSLog(@"cjgui: close requested: probe");
    }
    NSLog(@"cjgui: main-thread drain");

    if (ctx.window) {
        [ctx.window close];
    }

    return CJGUI_INTERNAL_RENDERER_OK;
}

// ---- ABI: destroy ----

// Pure final-retirement test. It does not unbind, cancel input, or modify a
// queue. A Pending acquisition or a Ready empty poll is not an input payload;
// raw EVENT_NONE roots remain in the native queue while they are interpreted.
// Trace one state change, never mutate or drain the retained work. Bits 0..15
// name FIFO, transfers, file, full notice, reserved, rejected, recovery, tail,
// caret, claim, handoff, command, materializing, original key, marked, terminal;
// bit 16 is READY ticket, 17 retained nonterminal bytes, 18 unready modal exit.
static void CjguiTraceCloseNativeMask(CJGuiInternalSession *ctx, uint64_t mask) {
    if (!CjguiCloseLifecycleTraceEnabled() || !ctx || ctx.closeTraceNativeRows >= 64 ||
        (ctx.closeTraceHasNativeMask && ctx.closeTraceLastNativeMask == mask)) return;
    ctx.closeTraceHasNativeMask = YES; ctx.closeTraceLastNativeMask = mask; ctx.closeTraceNativeRows++;
    fprintf(stderr, "CJGUI_CLOSE_LIFECYCLE scope=native session=%llu generation=%llu preflight_mask=%llu\n",
        (unsigned long long)ctx.rendererSessionToken, (unsigned long long)ctx.sessionGeneration,
        (unsigned long long)mask);
}

static CjguiInternalRendererStatus CjguiPreflightSessionDestroy(CJGuiInternalSession *ctx) {
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.pendingInteractions.count || ctx.transfers.pendingTerminalCount ||
        ctx.transfers.pendingFileReadCount || ctx.pendingInputQueueFullNotice ||
        ctx.installedRangeSlotsReserved || ctx.rejectedAfterCaretInputs.count ||
        ctx.exportedCaretRecoveryBytes.count ||
        ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        (ctx.caretInputBranch.valid &&
         ctx.caretInputBranch.lastProducedSequence != ctx.caretInputBranch.settledSequence) ||
        (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled) ||
        (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed) ||
        ctx.activeCaretNavigation.ownerCommandReservedBytes ||
        ctx.materializingAfterCaretInput || ctx.interpretingOriginalCommandKey ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText ||
        ctx.composableSceneOverlay.compositionTerminalInFlight) {
        if (CjguiCloseLifecycleTraceEnabled()) {
            uint64_t mask = (ctx.pendingInteractions.count ? 1ull << 0 : 0) |
                (ctx.transfers.pendingTerminalCount ? 1ull << 1 : 0) |
                (ctx.transfers.pendingFileReadCount ? 1ull << 2 : 0) | (ctx.pendingInputQueueFullNotice ? 1ull << 3 : 0) |
                (ctx.installedRangeSlotsReserved ? 1ull << 4 : 0) | (ctx.rejectedAfterCaretInputs.count ? 1ull << 5 : 0) |
                (ctx.exportedCaretRecoveryBytes.count ? 1ull << 6 : 0) |
                (ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ? 1ull << 7 : 0) |
                (ctx.caretInputBranch.valid && ctx.caretInputBranch.lastProducedSequence != ctx.caretInputBranch.settledSequence ? 1ull << 8 : 0) |
                (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled ? 1ull << 9 : 0) |
                (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed ? 1ull << 10 : 0) |
                (ctx.activeCaretNavigation.ownerCommandReservedBytes ? 1ull << 11 : 0) |
                (ctx.materializingAfterCaretInput ? 1ull << 12 : 0) | (ctx.interpretingOriginalCommandKey ? 1ull << 13 : 0) |
                (ctx.composableSceneOverlay.inputProxy.hasMarkedText ? 1ull << 14 : 0) |
                (ctx.composableSceneOverlay.compositionTerminalInFlight ? 1ull << 15 : 0);
            CjguiTraceCloseNativeMask(ctx, mask);
        }
        return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED;
    }
    NSUInteger index = CjguiOwnerPumpTicketIndex(ctx.rendererSessionToken);
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL ready = index != NSNotFound && gCjguiOwnerPumpTickets[index].session == ctx.rendererSessionToken &&
        gCjguiOwnerPumpTickets[index].sessionGeneration == ctx.sessionGeneration &&
        gCjguiOwnerPumpTickets[index].state == CjguiOwnerPumpTicketReady &&
        gCjguiOwnerPumpTickets[index].event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (ready) { CjguiTraceCloseNativeMask(ctx, 1ull << 16); return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED; }
    // A completed terminal pointer or ready modal-exit record may still own
    // scalar metadata. Existing destroy retires those charges after commit.
    uint64_t metadata = 0;
    CjguiPointerTerminalCustody *pointer = ctx.pointerTerminalCustody;
    if (pointer.completed &&
        ctx.installedRangeLocalTailSequence == ctx.installedRangeObservedAckSequence)
        metadata += pointer.chargedBytes;
    CjguiModalExitInput *exit = ctx.modalExitInput;
    if (exit.ready) metadata += exit.chargedBytes;
    if (ctx.retainedAfterCaretInputBytes > metadata || (exit && !exit.ready)) {
        CjguiTraceCloseNativeMask(ctx,
            (ctx.retainedAfterCaretInputBytes > metadata ? 1ull << 17 : 0) |
            (exit && !exit.ready ? 1ull << 18 : 0));
        return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED;
    }
    CjguiTraceCloseNativeMask(ctx, 0);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Caller has atomically marked this exact session destroyed after preflight.
// No refusal may follow the first irreversible retirement.
static CjguiInternalRendererStatus CjguiDestroyCommittedSession(uint64_t session,
                                                                 CJGuiInternalSession *ctx) {
    CjguiRetireFileChoice(ctx);
    // A completed pointer root is source metadata, not an outstanding user
    // payload. Release its last framework ownership before the payload gate:
    // ReleaseSession itself is beyond this gate, so waiting for it deadlocks.
    CjguiPointerTerminalCustody *pointer=ctx.pointerTerminalCustody;
    if(pointer.completed && !ctx.interpretingOriginalCommandKey && !ctx.materializingAfterCaretInput &&
        ctx.installedRangeLocalTailSequence==ctx.installedRangeObservedAckSequence) {
        BOOL hasOriginal=NO;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *original=q.originalCommandKey;
            if(original.pointerTerminal==pointer && original.phase<2) {hasOriginal=YES;break;}
        }
        if(!hasOriginal) {
            CjguiRetirePointerTerminalCharge(ctx,pointer);
            ctx.pointerTerminalCustody=nil;
        }
    }
    CjguiTerminateModalExitInput(ctx,"window_closed");
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,1);
    if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugBoundary("before_destroy",session,ctx);
    // Remove scalar requester/subscriber interests while this token and
    // generation are still valid. A close never cancels another window's
    // shared load, but it must make this window invisible to late completion.
    CjguiCancelSelectionTransferBPreparation(ctx.selectionTransferCapsule);
    CjguiDiscardSelectionBSpare(ctx);
    CjguiRemoveComposableImageSubscriptions(ctx);
    CjguiCancelTextPreparationWorker(ctx.composablePreparation);
    CjguiCancelDrawableSlot(ctx);
    for (CjguiComposablePreparation *preparation in ctx.retiringComposablePreparations)
        CjguiCancelTextPreparationWorker(preparation);
    CjguiClearWorkloadAttemptCounts((NSUInteger)(session - 1), ctx.sessionGeneration);
    CjguiRetirePreparationAdvance(session, 0);
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,2);
    ctx.stagedModalReturn = nil;
    ctx.acceptedModalReturn = nil;
    ctx.residentTextSource = nil;
    CjguiInvalidateCoordinateLifetimeForIdentity(session,ctx.sessionGeneration);
    ctx.composablePreparation = nil;
    [ctx.retiringComposablePreparations removeAllObjects];
    [ctx.inputTransactions releaseAllSourceProxyPreparations];
    [ctx.transfers cancelPendingTransfers];
#ifdef CJGUI_INTERNAL_TESTING
    // The retained-item seam is process-test-only. Clearing it as any native
    // session retires guarantees a later probe cannot call an item from a
    // prior lifecycle after windows begin closing.
    gCjguiCapturedComposableCommandMenuItem = nil;
#endif
    [ctx.composableCommandMenuItems removeAllObjects];
    [ctx.stagedComposableCommandMenuItems removeAllObjects];
    ctx.composableCommandMenuVersion = 0;
    ctx.stagedComposableCommandMenuVersion = 0;
    if (ctx.window == NSApp.keyWindow) CjguiRebuildComposableCommandMenuForKeyWindow();

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,3);
    if (ctx.view) {
        [ctx.diagnosticOverlay removeFromSuperview];
        ctx.diagnosticOverlay = nil;
        [ctx.sharedOperationOverlay removeFromSuperview];
        ctx.sharedOperationOverlay = nil;
        [ctx.sharedEditingFormOverlay removeFromSuperview];
        ctx.sharedEditingFormOverlay = nil;
        [ctx.view invalidateBridgeResources];
    }
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,4);
    if (ctx.window) {
        [NSApp removeWindowsItem:ctx.window];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSWindowDidChangeBackingPropertiesNotification
                                                      object:ctx.window];
        [[NSWorkspace.sharedWorkspace notificationCenter] removeObserver:ctx
                                                                    name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                                                                  object:nil];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidBecomeActiveNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidResignActiveNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidHideNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidUnhideNotification object:ctx.app];
        [ctx.window setDelegate:nil];
        objc_setAssociatedObject(ctx.window, &CJGuiSessionWindowAssociationKey, nil,
                                 OBJC_ASSOCIATION_ASSIGN);
        // Hidden/minimized windows still belong to NSApp until actually closed.
        // Retire that lifetime before releasing the session, regardless of visibility.
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,5);
        [ctx.window close];
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,6);
        [ctx.window setContentView:nil];
    }

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,7);
    // Destroy ends this window's resource responsibility even when a normal
    // callback/autorelease scope still retains the retired session or overlay.
    // Workers already hold their own frozen input leases; other windows do not
    // share this accepted scene graph.
    CJGuiInternalComposableSceneOverlay *retiredOverlay=(id)ctx.composableSceneOverlay;
    retiredOverlay.nodes=@[];
    // Reuse normal removal semantics, including AX elements held by clients.
    [retiredOverlay reconcileAccessibilityActions];
    [retiredOverlay.multilineLayoutCache removeAllObjects];
    [retiredOverlay.multilineLayoutCacheOrder removeAllObjects];
    [retiredOverlay removeFromSuperview];
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,8);
    ctx.composableSceneOverlay=nil;
    ctx.view = nil;
    ctx.windowMaterialView = nil;
    ctx.windowOpaqueFallbackView = nil;
    ctx.windowContentHost = nil;
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,9);
    [ctx.composableNodes removeAllObjects];
    [ctx.stagedComposableNodes removeAllObjects];
    [ctx.composableCommandMenuItems removeAllObjects];
    [ctx.stagedComposableCommandMenuItems removeAllObjects];
    // Retire the composable data-transfer declarations with the session. The
    // accepted/staged arrays are the only strong owners of those items; a
    // closed window must not keep its last accepted declarations alive, and a
    // late callback must not find them under a destroyed session.
    [ctx.transfers retireDeclarations];
    // Other windows keep the shared domain, but no candidate or accepted
    // image in this retired session can own its transfer bytes or texture.
    // Leases held by this session end with it, before the orphan prune decides.
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,10);
    CjguiSettleComposableImageCandidateLeases(ctx.composableImageDomain, ctx, YES);
    CjguiPruneUnreferencedComposableTransferResources(ctx.composableImageDomain);
    CjguiReleaseComposableImageDomain(ctx);
    ctx.composableImageDomain = nil;
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,11);
    ctx.window = nil;
    ctx.commandQueue = nil;
    ctx.device = nil;
    ctx.app = nil;

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,12);
    CjguiReleaseSession(session);
    if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugBoundary("after_destroy",session,ctx);
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,13);
    NSLog(@"cjgui: destroy complete");
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_exit_preflight(uint64_t session,
                                                                    uint64_t *generation) {
    if (!generation) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *generation = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_exit_preflight(session, generation);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
    if (status == CJGUI_INTERNAL_RENDERER_OK) *generation = ctx.sessionGeneration;
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_exit_commit(const uint64_t *sessions,
                                                                 const uint64_t *generations,
                                                                 uint32_t count) {
    if (!sessions || !generations || count == 0 || count > 4)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_exit_commit(sessions, generations, count);
        });
        return status;
    }
    NSMutableArray<CJGuiInternalSession *> *participants = [NSMutableArray arrayWithCapacity:count];
    for (uint32_t i = 0; i < count; ++i) {
        for (uint32_t j = 0; j < i; ++j)
            if (sessions[i] == sessions[j]) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CJGuiInternalSession *ctx = CjguiLookupSession(sessions[i]);
        if (!ctx || ctx.sessionGeneration != generations[i]) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        [participants addObject:ctx];
    }
    // Logical close for the whole set precedes every synchronous AppKit
    // notification. No event loop, business callback or wait lies in between.
    for (CJGuiInternalSession *ctx in participants) ctx.destroyed = YES;
    for (uint32_t i = 0; i < count; ++i) {
        CjguiInternalRendererStatus status = CjguiDestroyCommittedSession(sessions[i], participants[i]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_destroy(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_SESSION_DESTROY, ^{
            status = cjgui_internal_renderer_destroy(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    ctx.destroyed = YES;
    return CjguiDestroyCommittedSession(session, ctx);
}

#ifdef CJGUI_INTERNAL_TESTING
static id gCjguiExitCloseReentryObserver;
static uint32_t gCjguiExitCloseReentryObserved, gCjguiExitCloseReentryAllTerminal;
static uint32_t gCjguiExitCloseReentryAccepted;

CjguiInternalRendererStatus cjgui_internal_renderer_test_arm_exit_close_reentry(
    uint64_t first, uint64_t sibling, uint32_t siblingNodeIndex) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *a = CjguiLookupSession(first);
        CJGuiInternalSession *b = CjguiLookupSession(sibling);
        if (!a || !b || a.destroyed || b.destroyed || !a.window ||
            siblingNodeIndex >= b.composableNodes.count) return;
        if (gCjguiExitCloseReentryObserver)
            [[NSNotificationCenter defaultCenter] removeObserver:gCjguiExitCloseReentryObserver];
        gCjguiExitCloseReentryObserved = 0; gCjguiExitCloseReentryAllTerminal = 0;
        gCjguiExitCloseReentryAccepted = 0;
        gCjguiExitCloseReentryObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:NSWindowWillCloseNotification object:a.window queue:nil
            usingBlock:^(NSNotification *notification) {
                (void)notification;
                gCjguiExitCloseReentryObserved += 1;
                gCjguiExitCloseReentryAllTerminal = a.destroyed && b.destroyed;
                gCjguiExitCloseReentryAccepted = CjguiEnqueueComposableInteraction(b,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED,
                    siblingNodeIndex, @"late", NSMakeRange(0, 0));
            }];
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_read_exit_close_reentry(
    uint32_t *observed, uint32_t *allTerminal, uint32_t *accepted) {
    if (!observed || !allTerminal || !accepted) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        *observed = gCjguiExitCloseReentryObserved;
        *allTerminal = gCjguiExitCloseReentryAllTerminal;
        *accepted = gCjguiExitCloseReentryAccepted;
        if (gCjguiExitCloseReentryObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:gCjguiExitCloseReentryObserver];
            gCjguiExitCloseReentryObserver = nil;
        }
    });
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif

// ---- ABI: occupiedSessionCount ----

uint32_t cjgui_internal_renderer_occupied_session_count(void) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return 0;
        }
        __block uint32_t count = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            count = cjgui_internal_renderer_occupied_session_count();
        });
        return count;
    }
    uint32_t count = 0;
    for (NSUInteger i = 0; i < kCjguiSessionCapacity; i++) {
        if (gCjguiSessionOccupied[i]) {
            count++;
        }
    }
    return count;
}

// Diagnostic collections are weak, bounded by this owned application run and
// read only inside a local pool. No owner or graph escapes as a diagnostic.
static NSHashTable *gFontDebugNodes,*gFontDebugSessions;
static pthread_mutex_t gFontDebugWeakLock=PTHREAD_MUTEX_INITIALIZER;
void CjguiFontLifetimeDebugTrack(id object,uint32_t kind){
    if(!object || !CjguiFontLifetimeDebugEnabled())return;
    @autoreleasepool {
        pthread_mutex_lock(&gFontDebugWeakLock);
        if(!gFontDebugNodes){
            NSPointerFunctionsOptions options=NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality;
            gFontDebugNodes=[NSHashTable hashTableWithOptions:options];gFontDebugSessions=[NSHashTable hashTableWithOptions:options];
        }
        [(kind?gFontDebugSessions:gFontDebugNodes) addObject:object];
        pthread_mutex_unlock(&gFontDebugWeakLock);
    }
}

static void CjguiFontDebugWalk(id object,NSString *role,uint64_t owner,NSUInteger depth,NSMutableSet *seen){
    if(!object || depth>6 || seen.count>=2048)return;
    NSValue *identity=[NSValue valueWithPointer:(__bridge void *)object];if([seen containsObject:identity])return;[seen addObject:identity];
    if([object isKindOfClass:CjguiFontGeneration.class]){
        fprintf(stderr,"FONT_LIFE hold role=%s owner=%llu code=%u acquires=%llu\n",role.UTF8String,(unsigned long long)owner,((CjguiFontGeneration *)object).debugCode,(unsigned long long)((CjguiFontGeneration *)object).debugAcquires);return;
    }
    if([object isKindOfClass:CJGuiInternalComposableSceneNode.class]){
        CJGuiInternalComposableSceneNode *node=object;
        if(node.baseFontLease || node.runFontLeases.count){
            fprintf(stderr,"FONT_LIFE node role=%s owner=%llu id=%lld projection=%llu\n",role.UTF8String,(unsigned long long)owner,(long long)node.node.nodeId,(unsigned long long)node.node.projectionVersion);
            CjguiFontDebugWalk(node.baseFontLease,[role stringByAppendingString:@".base"],owner,depth+1,seen);
            CjguiFontDebugWalk(node.runFontLeases,[role stringByAppendingString:@".runs"],owner,depth+1,seen);
        }return;
    }
    if([object isKindOfClass:NSArray.class] || [object isKindOfClass:NSSet.class]){
        NSUInteger count=0;for(id value in object){if(count++>=256)break;CjguiFontDebugWalk(value,role,owner,depth+1,seen);}return;
    }
    if([object isKindOfClass:NSDictionary.class]){
        NSUInteger count=0;for(id key in object){if(count++>=256)break;CjguiFontDebugWalk(object[key],role,owner,depth+1,seen);}return;
    }
    NSString *name=NSStringFromClass([object class]);
    if(![name hasPrefix:@"Cjgui"] && ![name hasPrefix:@"CJGui"])return;
    for(Class cls=[object class];cls && cls!=NSObject.class;cls=class_getSuperclass(cls)){
        unsigned count=0;objc_property_t *properties=class_copyPropertyList(cls,&count);
        for(unsigned i=0;i<count;i++){
            const char *attrs=property_getAttributes(properties[i]);
            if(!attrs || strncmp(attrs,"T@",2) || attrs[2]=='?' || (!strstr(attrs,",&") && !strstr(attrs,",C")))continue;
            NSString *key=@(property_getName(properties[i]));
            @try{CjguiFontDebugWalk([object valueForKey:key],[role stringByAppendingFormat:@".%@",key],owner,depth+1,seen);}@catch(NSException *e){}
        }free(properties);
    }
}
void CjguiFontLifetimeDebugVisit(id object,const char *role,uint64_t owner){
    if(!CjguiFontLifetimeDebugEnabled())return;
    @autoreleasepool{CjguiFontDebugWalk(object,@(role),owner,0,[NSMutableSet new]);}
}
void CjguiFontLifetimeDebugBoundary(const char *phase,uint64_t token,id retiring){
    if(!CjguiFontLifetimeDebugEnabled())return;
    if(!CjguiIsMainThread()){dispatch_sync(dispatch_get_main_queue(),^{CjguiFontLifetimeDebugBoundary(phase,token,retiring);});return;}
    @autoreleasepool{
        fprintf(stderr,"FONT_LIFE boundary=%s token=%llu\n",phase,(unsigned long long)token);
        for(NSUInteger i=0;i<kCjguiSessionCapacity;i++)if(gCjguiSessionOccupied[i]){
            CJGuiInternalSession *ctx=gCjguiSessions[i];
            fprintf(stderr,"FONT_LIFE root=session token=%llu generation=%llu destroyed=%d gpu_inflight=%lu\n",(unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,ctx.destroyed,(unsigned long)ctx.submittedTextLedger.count);
            CjguiFontLifetimeDebugVisit(ctx,"root_session",ctx.rendererSessionToken);
        }
        if(retiring)CjguiFontLifetimeDebugVisit(retiring,"retiring_callback_scope",token);
        CjguiTextWorkVisitJobs(^(CjguiTextPreparationWorkerJob *job) {
            fprintf(stderr,"FONT_LIFE text_slot generation=%llu worker=%d consumer=%d state=%u\n",
                (unsigned long long)job.generation,job.workerLive,job.consumerLive,job.state);
            CjguiFontLifetimeDebugVisit(job.input,"root_text_slot",job.generation);
        });
        CjguiAsyncFontLifetimeDebugOwners();
        pthread_mutex_lock(&gFontDebugWeakLock);
        NSArray *nodes=gFontDebugNodes.allObjects,*sessions=gFontDebugSessions.allObjects;
        pthread_mutex_unlock(&gFontDebugWeakLock);
        fprintf(stderr,"FONT_LIFE weak_observation nodes=%lu sessions=%lu not_root_evidence=true\n",(unsigned long)nodes.count,(unsigned long)sessions.count);
        NSUInteger weakVisited=0;for(id node in nodes){if(weakVisited++>=256)break;CjguiFontLifetimeDebugVisit(node,"weak_node_not_root",0);}
        for(CJGuiInternalSession *ctx in sessions)if(ctx.destroyed)CjguiFontLifetimeDebugVisit(ctx,"weak_retired_session_not_root",ctx.rendererSessionToken);
        fprintf(stderr,"FONT_LIFE boundary_end=%s\n",phase);
    }
}
