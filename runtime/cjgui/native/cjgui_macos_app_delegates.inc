@interface CJGuiInternalApplicationTerminationDelegate : NSObject <NSApplicationDelegate>
@end

static BOOL CjguiEnqueueApplicationExit(CJGuiInternalSession *session) {
    if (session.composableNodes.count != 0) {
        return CjguiEnqueueComposableInteraction(session,
            CJGUI_INTERNAL_RENDERER_EVENT_APPLICATION_EXIT_REQUESTED, 0, @"", NSMakeRange(0, 0));
    }

    // Before first acceptance there is no control identity. Quit is a
    // lifecycle event, so keep it in the exact key session's FIFO with no
    // node instead of routing it to an arbitrary process-loop owner.
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) return NO;
    CJGuiInternalQueuedInteraction *intent = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_APPLICATION_EXIT_REQUESTED
        recordIndex:0 selectionStart:0 selectionEnd:0 formText:@""
        nodeId:0 projectionVersion:session.composableSceneVersion resourceId:-1 nodeKind:0];
    if (!intent) return NO;
    [session.pendingInteractions addObject:intent];
    CjguiOwnerPumpTicketNoteWork(session);
    return YES;
}

@implementation CJGuiInternalApplicationTerminationDelegate

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    if (atomic_load_explicit(&gCjguiApplicationExitRequestPending, memory_order_acquire)) {
        CjguiCloseDelegateTrace("already_pending", 0);
        return NSTerminateCancel;
    }
    CJGuiInternalSession *session = CjguiComposableCommandMenuKeySession();
    if (!session) {
        // A Cangjie Application or single-window Host can remain active
        // without a key window. Its lifecycle reference keeps Quit pending
        // for the owner turn. With no such reference, AppKit can terminate
        // after the existing cleanup gate.
        if (atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_acquire) == 0) {
            CjguiCloseDelegateTrace("unkeyed_no_lifecycle", 0);
            if (CjguiApplicationHasPendingCleanup()) {
                cjgui_internal_renderer_request_application_stop();
                return NSTerminateCancel;
            }
            return NSTerminateNow;
        }
        atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, true, memory_order_release);
        atomic_store_explicit(&gCjguiApplicationExitRequestPending, true, memory_order_release);
        CjguiCloseDelegateTrace("unkeyed_pending", 0);
        cjgui_internal_renderer_owner_notify_work();
        return NSTerminateCancel;
    }
    if (!CjguiEnqueueApplicationExit(session)) {
        CjguiCloseDelegateTrace("enqueue_refused", session.rendererSessionToken);
        // Do not close a live framework application merely because its FIFO
        // is full. The unchanged owner remains usable and a later Quit can
        // retry after the normal pump drains it.
        return NSTerminateCancel;
    }
    atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, false, memory_order_release);
    atomic_store_explicit(&gCjguiApplicationExitRequestPending, true, memory_order_release);
    CjguiCloseDelegateTrace("event_42_enqueued", session.rendererSessionToken);
    return NSTerminateCancel;
}

@end

static void CjguiQueueDocumentOpenURLs(NSArray<NSURL *> *urls);

@interface CJGuiInternalDocumentApplicationDelegate : CJGuiInternalApplicationTerminationDelegate
@end

@implementation CJGuiInternalDocumentApplicationDelegate

- (void)application:(NSApplication *)sender openURLs:(NSArray<NSURL *> *)urls {
    (void)sender;
    if (getenv("CJGUI_DOCUMENT_OPEN_TRACE")) {
        fprintf(stderr, "CJGUI_DOCUMENT_OPEN_APPKIT pid=%d mono_ns=%llu count=%lu\n",
            getpid(), (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), (unsigned long)urls.count);
        fflush(stderr);
    }
    CjguiQueueDocumentOpenURLs(urls);
}

@end

static CJGuiInternalApplicationTerminationDelegate *gCjguiApplicationTerminationDelegate;

static void CjguiInstallApplicationDelegate(NSApplication *app, BOOL opensDocuments) {
    if (!app || (app.delegate && app.delegate != gCjguiApplicationTerminationDelegate)) return;
    if (opensDocuments &&
        ![gCjguiApplicationTerminationDelegate isKindOfClass:CJGuiInternalDocumentApplicationDelegate.class]) {
        gCjguiApplicationTerminationDelegate = [[CJGuiInternalDocumentApplicationDelegate alloc] init];
    } else if (!gCjguiApplicationTerminationDelegate) {
        gCjguiApplicationTerminationDelegate = [[CJGuiInternalApplicationTerminationDelegate alloc] init];
    }
    app.delegate = gCjguiApplicationTerminationDelegate;
}

void cjgui_internal_renderer_prepare_document_open_requests(void) {
    if (!CjguiIsMainThread()) return;
    id types = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
    if (![types isKindOfClass:NSArray.class] || [types count] == 0) return;
    CjguiInstallApplicationDelegate([NSApplication sharedApplication], YES);
}

static CjguiInternalRendererStatus CjguiEnsureApp(NSApplication **outApp) {
    NSApplication *app = [NSApplication sharedApplication];
    if (!app) {
        return CJGUI_INTERNAL_RENDERER_APP_INIT_FAILED;
    }
    if (app.activationPolicy == NSApplicationActivationPolicyProhibited) {
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    }
    CjguiInstallApplicationDelegate(app, NO);
    *outApp = app;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static uint64_t CjguiAllocateSession(CJGuiInternalSession *session) {
    if(!session || !gCjguiNextSessionGeneration || gCjguiNextSessionGeneration==UINT64_MAX)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    for (NSUInteger i = 0; i < kCjguiSessionCapacity; i++) {
        if (!gCjguiSessionOccupied[i]) {
            CjguiClearPointerStreamSnapshotsForSlot(i);
            CjguiClearOwnerConsumedPointerGeometryForSlot(i);
            session.sessionGeneration = gCjguiNextSessionGeneration;
            gCjguiNextSessionGeneration += 1;
            gCjguiSessionOccupied[i] = YES;
            atomic_store(&gCjguiSourceInstallRequest[i], 0);
            atomic_store(&gCjguiSourceInstallEpoch[i], 0);
            CjguiResetCoordinateLifetimeForSlot(i);
            atomic_store_explicit(&gCjguiCoordinateSessionGeneration[i],session.sessionGeneration,memory_order_relaxed);
            session.coordinateLifetimeGeneration=1;
            CjguiPublishCoordinateLifetimeForSlot(i);
            CjguiInitializeSelectionTransferSlot(i, session.sessionGeneration);
            gCjguiSessions[i] = session;
            // Token = (slot index + 1) so 0 stays the invalid sentinel.
            session.rendererSessionToken = (uint64_t)(i + 1);
            CjguiPublishWorkloadAttemptCounts(session);
            CjguiPublishPumpedFormText(session);
            // Bind the view to its session only now: the view was created before
            // the token existed, so the earlier assignment wrote a zero and the
            // raster path could not reach session-scoped presentation data.
            if (session.view) {
                session.view.sessionToken = session.rendererSessionToken;
                session.view.coordinateSessionGeneration=session.sessionGeneration;
            }
            if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugTrack(session,1);
            return session.rendererSessionToken;
        }
    }
    return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
}

static CJGuiInternalSession *CjguiLookupSession(uint64_t token) {
    if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || token > kCjguiSessionCapacity) {
        return nil;
    }
    NSUInteger idx = (NSUInteger)(token - 1);
    if (!gCjguiSessionOccupied[idx]) {
        return nil;
    }
    return gCjguiSessions[idx];
}

static BOOL CjguiWindowReduceTransparency(CJGuiInternalSession *session) {
#ifdef CJGUI_INTERNAL_TESTING
    if (session.testWindowBackgroundEnvironmentOverrideEnabled)
        return session.testWindowBackgroundReduceTransparency;
#endif
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
}

static void CjguiSetOpaqueWindowFallback(CJGuiInternalSession *session) {
    if (!session) return;
    session.windowMaterialView.hidden = YES;
    session.windowOpaqueFallbackView.hidden = NO;
    session.windowBackgroundHostAppliedSystem = NO;
}

static uint32_t CjguiWindowColorSchemeForAppearance(NSAppearance *appearance) {
    NSAppearance *resolved = appearance ?: NSApp.effectiveAppearance;
    NSAppearanceName match = [resolved bestMatchFromAppearancesWithNames:
        @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [match isEqualToString:NSAppearanceNameDarkAqua] ? 2u : 1u;
}

static void CjguiSetWindowBackgroundScheme(CJGuiInternalSession *session, uint32_t colorScheme) {
    if (!session) return;
    if (colorScheme != 1 && colorScheme != 2) colorScheme = 2;
    if (session.windowMaterialView) {
        session.windowMaterialView.appearance = [NSAppearance appearanceNamed:
            colorScheme == 1 ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
    }
    if (session.windowOpaqueFallbackView.wantsLayer) {
        NSColor *color = colorScheme == 1
            ? [NSColor colorWithCalibratedRed:0.94 green:0.95 blue:0.97 alpha:1.0]
            : [NSColor colorWithCalibratedRed:0.08 green:0.16 blue:0.20 alpha:1.0];
        session.windowOpaqueFallbackView.layer.backgroundColor = color.CGColor;
    }
}

// Runs only as part of scene presentation, except that the reduce-transparency
// notification may synchronously reveal the already resident opaque fallback.
// The visual-effect getter proves AppKit host installation, not displayed pixels.
static BOOL CjguiApplyWindowBackground(CJGuiInternalSession *session, uint32_t requestedMode,
                                       uint32_t colorScheme,
                                       uint32_t *outActualMode, uint32_t *outReason) {
    if (outActualMode) *outActualMode = 0;
    if (outReason) *outReason = requestedMode == 0 ? 0 : 3;
    if (!session || !session.windowContentHost || !session.windowOpaqueFallbackView) return NO;
    CjguiSetWindowBackgroundScheme(session, colorScheme);
    if (requestedMode == 0) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 0;
        session.windowBackgroundFallbackReason = 0;
        if (outActualMode) *outActualMode = 0;
        if (outReason) *outReason = 0;
        return YES;
    }
    if (requestedMode != 1) return NO;
    BOOL reduce = CjguiWindowReduceTransparency(session);
    session.windowBackgroundReduceTransparency = reduce;
    if (reduce) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 2;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 2;
        return YES;
    }
    if (!session.windowMaterialView) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 3;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 3;
        return YES;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session.forcedWindowMaterialPrepareFailures > 0) {
        session.forcedWindowMaterialPrepareFailures -= 1;
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 4;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 4;
        return YES;
    }
#endif
    NSVisualEffectView *material = session.windowMaterialView;
    material.material = NSVisualEffectMaterialUnderWindowBackground;
    material.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    material.state = NSVisualEffectStateFollowsWindowActiveState;
    if (!material.superview || material.superview != session.windowContentHost) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 5;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 5;
        return YES;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session.forcedWindowMaterialHostApplyFailures > 0) {
        session.forcedWindowMaterialHostApplyFailures -= 1;
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 5;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 5;
        return YES;
    }
#endif
    session.windowOpaqueFallbackView.hidden = YES;
    material.hidden = NO;
    session.windowBackgroundHostAppliedSystem = YES;
    session.windowBackgroundActualMode = 1;
    session.windowBackgroundFallbackReason = 1;
    if (outActualMode) *outActualMode = 1;
    if (outReason) *outReason = 1;
    return YES;
}

static void CjguiReleaseSession(uint64_t token) {
    CjguiFlushFrameCadence();
    if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || token > kCjguiSessionCapacity) {
        return;
    }
    NSUInteger idx = (NSUInteger)(token - 1);
    CJGuiInternalSession *retiring=gCjguiSessions[idx];
    [retiring.composableSceneOverlay stopAcceptedScenePresent];
    CjguiCancelOriginalCommandKeys(retiring,nil,"window_closed");
    for(CJGuiInternalQueuedInteraction *q in [retiring.pendingInteractions copy])
        if(q.originalCommandKey) {
            CjguiFinishOriginalCommandKey(retiring,q.originalCommandKey,"window_closed",0);
            [retiring.pendingInteractions removeObjectIdenticalTo:q];
        }
    CjguiClearWorkloadAttemptCounts(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearWindowBackgroundSnapshotForSlot(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearViewportSnapshotForSlot(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearPointerStreamSnapshotsForSlot(idx);
    CjguiClearFormTextSnapshot(idx);
    atomic_store(&gCjguiSourceInstallRequest[idx], 0);
    atomic_store(&gCjguiSourceInstallEpoch[idx], 0);
    CjguiRetireSelectionTransferSlot(idx, gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    if(gCjguiSessions[idx])
        CjguiInvalidateCoordinateLifetimeForIdentity(token,gCjguiSessions[idx].sessionGeneration);
    atomic_store_explicit(&gCjguiCoordinateSessionGeneration[idx],0,memory_order_release);
    CjguiClearPointerBeginOriginsForSlot(idx);
    CjguiClearOwnerConsumedPointerGeometryForSlot(idx);
    gCjguiSessionOccupied[idx] = NO;
    gCjguiSessions[idx] = nil;
}
