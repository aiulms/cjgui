// Accepted Metal frame encoding, submission and completion.

// ---- ABI: presentClear ----

static id<MTLTexture> CjguiComposableMultisampleTarget(CJGuiInternalMetalView *view, id<MTLTexture> drawableTexture) {
    if (!view || !drawableTexture || drawableTexture.width == 0 || drawableTexture.height == 0) return nil;
    id<MTLTexture> existing = view.composableMultisampleTexture;
    if (existing && existing.width == drawableTexture.width && existing.height == drawableTexture.height &&
        existing.pixelFormat == drawableTexture.pixelFormat && existing.sampleCount == 4) {
        return existing;
    }
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:drawableTexture.pixelFormat
                                                                                             width:drawableTexture.width
                                                                                            height:drawableTexture.height
                                                                                         mipmapped:NO];
    descriptor.textureType = MTLTextureType2DMultisample;
    descriptor.sampleCount = 4;
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> replacement = [view.device newTextureWithDescriptor:descriptor];
    if (!replacement) return nil;
    view.composableMultisampleTexture = replacement;
    return replacement;
}

// MSAA is a vector-edge quality choice, not a blanket cost for text/forms.
// The committed native node array is the same accepted snapshot consumed by
// painter order and hit testing, so this scan cannot observe a partial scene.
static BOOL CjguiComposableSceneNeedsMultisampling(NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.hasVectorGeometry) return YES;
    }
    return NO;
}

// Ordinary macOS presents settle synchronously. A testing-only hold defers
// one real staged commit until explicit resolution, exercising the shared
// pending protocol. Receipt reads and ACKs obey the same AppKit owner thread
// as the session table and staged resource graph.
CjguiInternalRendererStatus
cjgui_internal_renderer_query_present(uint64_t session, uint64_t ticketId,
                                      CjguiInternalRendererPresentReceipt *outReceipt) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            ticketId, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
            status = cjgui_internal_renderer_query_present(session, ticketId, outReceipt);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        });
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, ticketId, dispatch, traceGeneration,
            CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        return status;
    }
    if (outReceipt) memset(outReceipt, 0, sizeof(CjguiInternalRendererPresentReceipt));
    if (ticketId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.testPendingComposableTicket == ticketId) {
        ctx.testComposableTicketQueryCount += 1;
        if (outReceipt) *outReceipt = ctx.testPendingComposableReceipt;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
#endif
    if (outReceipt) {
        outReceipt->ticketId = ticketId;
        outReceipt->decision = CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_NONE;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_acknowledge_present(uint64_t session, uint64_t ticketId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            ticketId, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
            status = cjgui_internal_renderer_acknowledge_present(session, ticketId);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        });
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, ticketId, dispatch, traceGeneration,
            CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        return status;
    }
    if (ticketId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.testPendingComposableTicket == ticketId && ctx.testPendingComposableReceipt.settled) {
        ctx.testPendingComposableTicket = 0;
        CjguiInternalRendererPresentReceipt empty = {0};
        ctx.testPendingComposableReceipt = empty;
        ctx.testComposableTicketAckCount += 1;
    }
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_present_ticket_stats(uint64_t session,
                                             CjguiInternalRendererPresentTicketStats *out) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_present_ticket_stats(session, out);
        });
        return status;
    }
    if (!out) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(out, 0, sizeof(*out));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    // macOS 同步提交没有票据，计数恒为 0，但 available=1：这些 0 是真实读数，
    // 不是“平台未实现”。
    out->available = 1;
#ifdef CJGUI_INTERNAL_TESTING
    out->nextTicketId = (int64_t)(ctx.testNextComposableTicket + 1);
    out->unackedTicketId = (int64_t)ctx.testPendingComposableTicket;
    out->queryCount = (int64_t)ctx.testComposableTicketQueryCount;
    out->ackCount = (int64_t)ctx.testComposableTicketAckCount;
    out->acceptedCount = (int64_t)ctx.testComposableTicketAcceptedCount;
    out->rejectedCount = (int64_t)ctx.testComposableTicketRejectedCount;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus
cjgui_internal_renderer_test_hold_next_composable_present(uint64_t session) {
    __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            result = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        } else if (ctx.testPendingComposableTicket != 0) {
            result = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        } else {
            ctx.testHoldNextComposablePresent = 1;
            result = CJGUI_INTERNAL_RENDERER_OK;
        }
    });
    return result;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_resolve_pending_composable_present(uint64_t session) {
    __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            result = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        if (ctx.testPendingComposableTicket == 0) return;
        CjguiInternalRendererPresentReceipt receipt = ctx.testPendingComposableReceipt;
        if (receipt.settled) { result = receipt.terminalStatus; return; }
        CjguiInternalRendererFrameObservation observed = {0};
        ctx.testResolvingComposableTicket = YES;
        CjguiInternalRendererStatus status = cjgui_internal_renderer_present_composable_scene(session, &observed);
        ctx.testResolvingComposableTicket = NO;
        receipt.terminalStatus = status;
        receipt.decision = status == CJGUI_INTERNAL_RENDERER_OK ||
            status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED
                ? CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED
                : CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED;
        receipt.resyncRequired = receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED ? 1 : 0;
        receipt.observation = observed;
        receipt.settled = 1;
        ctx.testPendingComposableReceipt = receipt;
        if (receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED)
            ctx.testComposableTicketAcceptedCount += 1;
        else ctx.testComposableTicketRejectedCount += 1;
        result = status;
    });
    return result;
}
#endif

// Minimal call boundaries inside the already observed frame-present span.
// These use the existing fixed-capacity recorder and the actual OS thread;
// they neither move work out of the owner turn nor classify a wait by CPU.
static uint64_t CjguiFrameCallBegin(CJGuiInternalSession *ctx, uint32_t phase) {
    return CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, ctx.rendererSessionToken,
        CjguiOwnerTraceCurrentTurn(),
        ctx.composableSceneVersion, 0, ctx.sessionGeneration, phase, 0);
}
static void CjguiFrameCallEnd(CJGuiInternalSession *ctx, uint32_t phase, uint64_t span) {
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, ctx.rendererSessionToken,
        CjguiOwnerTraceCurrentTurn(),
        ctx.composableSceneVersion, 0, ctx.sessionGeneration, phase, span);
}

// The existing cadence stream keeps its callback rows. This bounded companion
// stream adds the external join and separates callback and later property reads.
typedef struct {
    CjguiFrameCadenceRecord cadence;
    uint64_t commandBuffer;
    uint32_t surfaceID;
} CjguiPresentationSubmission;

typedef struct {
    CjguiPresentationSubmission submission;
    const char *stage;
    uint64_t observed;
    uint32_t poolHeld, processPoolHolds;
    BOOL rawAvailable, readbackAvailable;
    double rawTime, readbackTime;
} CjguiPresentationTraceRow;

enum { CjguiPresentationTraceCapacity = 16384 };
static pthread_mutex_t gCjguiPresentationTraceLock = PTHREAD_MUTEX_INITIALIZER;
static CjguiPresentationTraceRow gCjguiPresentationTrace[CjguiPresentationTraceCapacity];
static size_t gCjguiPresentationTraceCount, gCjguiPresentationTraceDropped;
static _Atomic(uint32_t) gCjguiPresentationPoolHolds;

static void CjguiFlushPresentationTrace(void) {
    pthread_mutex_lock(&gCjguiPresentationTraceLock);
    const size_t count = gCjguiPresentationTraceCount;
    const size_t dropped = gCjguiPresentationTraceDropped;
    pthread_mutex_unlock(&gCjguiPresentationTraceLock);
    // Published rows are immutable. Exit I/O never holds up a callback or release.
    for (size_t i = 0; i < count; ++i) {
        CjguiPresentationTraceRow row = gCjguiPresentationTrace[i];
        CjguiFrameCadenceRecord r = row.submission.cadence;
        fprintf(stderr, "CJGUI_METAL_PRESENTATION stage=%s observed_ns=%llu pid=%d window=%lld "
            "session=%llu generation=%llu scene=%llu frame=%llu drawable_request=%llu "
            "drawable_id=%llu drawable_layer=%llu command_buffer=0x%llx iosurface=%u "
            "callback_drawable_id=%llu callback_drawable_layer=%llu "
            "raw_available=%u raw_presented_time=%.17g "
            "readback_available=%u readback_presented_time=%.17g "
            "pool_held=%u pool_capacity=%u process_pool_holds=%u "
            "cb_terminal_known=%u cb_status=%u cb_error=%lld\n",
            row.stage, (unsigned long long)row.observed, getpid(), (long long)(int64_t)r.windowNumber,
            (unsigned long long)r.session, (unsigned long long)r.generation,
            (unsigned long long)r.scene, (unsigned long long)r.frame,
            (unsigned long long)r.drawableRequest, (unsigned long long)r.submittedDrawableID,
            (unsigned long long)r.drawableLayer, (unsigned long long)row.submission.commandBuffer,
            row.submission.surfaceID, (unsigned long long)r.callbackDrawableID,
            (unsigned long long)r.callbackDrawableLayer, row.rawAvailable, row.rawTime,
            row.readbackAvailable, row.readbackTime, row.poolHeld, r.maximumDrawables,
            row.processPoolHolds, r.commandBufferTerminalKnown, r.commandBufferStatus,
            (long long)r.commandBufferErrorCode);
    }
    fprintf(stderr, "CJGUI_METAL_PRESENTATION_END count=%zu dropped=%zu process_pool_holds=%u\n",
        count, dropped, atomic_load(&gCjguiPresentationPoolHolds));
}

static void CjguiStorePresentationTrace(CjguiPresentationTraceRow row, const char *stage) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ atexit(CjguiFlushPresentationTrace); });
    row.stage = stage;
    row.observed = CjguiOwnerTraceNanoseconds();
    row.processPoolHolds = atomic_load(&gCjguiPresentationPoolHolds);
    pthread_mutex_lock(&gCjguiPresentationTraceLock);
    if (gCjguiPresentationTraceCount < CjguiPresentationTraceCapacity)
        gCjguiPresentationTrace[gCjguiPresentationTraceCount++] = row;
    else
        gCjguiPresentationTraceDropped++;
    pthread_mutex_unlock(&gCjguiPresentationTraceLock);
}

static uint32_t CjguiDrawableSurfaceID(id<MTLTexture> texture) {
    // An IOSurface is optional, including on some framebuffer-only paths.
    // Resolve the public getter if IOSurface is loaded. Existing SDK consumers
    // can keep their current linker flags.
    IOSurfaceRef surface = texture.iosurface;
    if (!surface) return 0;
    static uint32_t (*surfaceID)(IOSurfaceRef);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        surfaceID = (uint32_t (*)(IOSurfaceRef))dlsym(RTLD_DEFAULT, "IOSurfaceGetID");
    });
    return surfaceID ? surfaceID(surface) : 0;
}

static void CjguiTracePresentationAcquisition(CJGuiInternalSession *ctx, CjguiDrawableAcquireSlot *slot,
    id<CAMetalDrawable> drawable, const char *stage) {
    if (!CjguiFrameCadenceEnabled()) return;
    if (@available(macOS 10.15.4, *)) {
        CjguiFrameCadenceRecord acquisition = CjguiFrameCadenceDrawableSnapshot(ctx, slot);
        acquisition.submittedDrawableAvailable = drawable != nil;
        acquisition.submittedDrawableID = drawable.drawableID;
        CjguiStorePresentationTrace((CjguiPresentationTraceRow){.submission = {
            .cadence = acquisition, .surfaceID = CjguiDrawableSurfaceID(drawable.texture),
        }}, stage);
    }
}

static uint64_t CjguiPresentationDrawableLayer(id<MTLDrawable> drawable) {
    return [drawable respondsToSelector:@selector(layer)]
        ? (uint64_t)(uintptr_t)(__bridge void *)((id<CAMetalDrawable>)drawable).layer : 0;
}

static BOOL CjguiPresentationLifetimeMatches(CjguiFrameCadenceRecord cadence, uint64_t coordinate) {
    uint64_t generation = 0;
    uint64_t liveCoordinate = cjgui_internal_renderer_coordinate_lifetime(cadence.session, &generation);
    return coordinate && liveCoordinate == coordinate && generation == cadence.generation;
}

enum { CjguiPresentationSampleMs = 8, CjguiPresentationTimeoutMs = 25 };
static char gCjguiPresentationReadbackKey;

// The caller owns the ticket's monitor or its final reference.
static void CjguiReleasePresentationDrawable(id<MTLDrawable> __strong *drawable,
    CjguiPresentationTraceRow *row, const char *stage) {
    if (!*drawable) return;
    *drawable = nil;
    row->poolHeld = 0;
    atomic_fetch_sub(&gCjguiPresentationPoolHolds, 1);
    CjguiStorePresentationTrace(*row, stage);
}

// A session owns one ticket. Its only strong drawable reference is acquired
// in a matching zero callback, and exists only until the first positive
// sample, the deadline, or cancellation. Queued blocks capture it weakly.
@interface CjguiPresentationReadback : NSObject
- (instancetype)initWithSubmission:(CjguiPresentationSubmission)submission
    expected:(CjguiMacosPresentedScene)expected history:(CjguiMacosPresentedSceneHistory *)history
    hitScene:(CjguiMacPresentedHitScene *)hitScene;
- (BOOL)holdDrawable:(id<MTLDrawable>)drawable callback:(CjguiFrameCadenceRecord)callback;
- (void)finish:(const char *)stage;
@end

@implementation CjguiPresentationReadback {
    CjguiMacosPresentedScene _expected;
    CjguiMacosPresentedSceneHistory *_history;
    CjguiMacPresentedHitScene *_hitScene;
    CjguiPresentationTraceRow _row;
    id<MTLDrawable> _drawable;
    uint64_t _deadline;
    BOOL _finished;
}

- (instancetype)initWithSubmission:(CjguiPresentationSubmission)submission
    expected:(CjguiMacosPresentedScene)expected history:(CjguiMacosPresentedSceneHistory *)history
    hitScene:(CjguiMacPresentedHitScene *)hitScene {
    if (!(self = [super init])) return nil;
    _row.submission = submission;
    _expected = expected;
    _history = history;
    _hitScene = hitScene;
    return self;
}

- (void)finish:(const char *)stage {
    @synchronized (self) {
        if (_finished) return;
        _finished = YES;
        CjguiReleasePresentationDrawable(&_drawable, &_row, stage);
        _history = nil;
        _hitScene = nil;
    }
}

- (void)dealloc {
    CjguiReleasePresentationDrawable(&_drawable, &_row, "readback_retired");
}

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    [self finish:"readback_closed"];
}

- (void)scheduleSampleAfter:(uint64_t)delay {
    __weak CjguiPresentationReadback *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay),
        dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool { [weakSelf sampleDrawable]; }
        });
}

- (void)sampleDrawable {
    @synchronized (self) {
        if (!_drawable) return;
        const uint64_t now = CjguiOwnerTraceNanoseconds();
        if (!CjguiPresentationLifetimeMatches(_row.submission.cadence, _expected.coordinate)) {
            [self finish:"readback_retired"];
            return;
        }
        if (now >= _deadline) {
            CjguiFrameCadenceStore(_row.submission.cadence, "presented_readback_timeout", 0, YES);
            [self finish:"readback_timeout"];
            return;
        }
        _row.readbackAvailable = YES;
        _row.readbackTime = _drawable.presentedTime;
        const uint64_t actualTime = CjguiFrameCadenceHostNanoseconds(_row.readbackTime);
        if (actualTime) {
            CjguiMacosPresentedScene actual = _expected;
            actual.nanoseconds = actualTime;
            // History is keyed by generation and coordinate and rejects writes
            // after retirement. A readback keeps its own stage in cadence.
            [_history record:actual hitScene:_hitScene];
            CjguiFrameCadenceStore(_row.submission.cadence, "presented_readback", actualTime, YES);
            [self finish:"readback_confirmed"];
        } else {
            [self scheduleSampleAfter:MIN(_deadline - now, CjguiPresentationSampleMs * NSEC_PER_MSEC)];
        }
    }
}

- (BOOL)holdDrawable:(id<MTLDrawable>)drawable callback:(CjguiFrameCadenceRecord)callback {
    @synchronized (self) {
        if (_finished || _drawable ||
            !CjguiPresentationLifetimeMatches(callback, _expected.coordinate)) return NO;
        _row.submission.cadence = callback;
        _row.rawAvailable = callback.presentedRawAvailable;
        _row.rawTime = callback.presentedTimeRaw;
        _deadline = CjguiOwnerTraceNanoseconds() + CjguiPresentationTimeoutMs * NSEC_PER_MSEC;
        _drawable = drawable;
        _row.poolHeld = 1;
        atomic_fetch_add(&gCjguiPresentationPoolHolds, 1);
        CjguiStorePresentationTrace(_row, "readback_hold");
        [self scheduleSampleAfter:CjguiPresentationSampleMs * NSEC_PER_MSEC];
        return YES;
    }
}
@end

static void CjguiCancelPresentationReadback(CJGuiInternalSession *ctx, const char *stage) {
    if (!ctx) return;
    CjguiPresentationReadback *readback = objc_getAssociatedObject(ctx, &gCjguiPresentationReadbackKey);
    if (!readback) return;
    [readback finish:stage];
    [NSNotificationCenter.defaultCenter removeObserver:readback];
    objc_setAssociatedObject(ctx, &gCjguiPresentationReadbackKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CjguiPresentationReadback *CjguiBeginPresentationReadback(CJGuiInternalSession *ctx,
    CjguiPresentationSubmission submission, CjguiMacosPresentedScene expected,
    CjguiMacosPresentedSceneHistory *history, CjguiMacPresentedHitScene *hitScene) {
    CjguiCancelPresentationReadback(ctx, "readback_superseded");
    // Refuse an extra hold for two-buffer layers or while another acquisition
    // already has custody. Admission of the next request cancels this ticket
    // synchronously before the worker (or the direct caller) enters the pool.
    if (submission.cadence.maximumDrawables < 3 || ctx.view.drawableAcquireSlot.state ||
        ctx.closeRequested || ctx.destroyed || !expected.coordinate) {
        CjguiStorePresentationTrace((CjguiPresentationTraceRow){.submission = submission}, "readback_not_armed");
        return nil;
    }
    CjguiPresentationReadback *readback = [[CjguiPresentationReadback alloc] initWithSubmission:submission
        expected:expected history:history hitScene:hitScene];
    if (ctx.window)
        [NSNotificationCenter.defaultCenter addObserver:readback selector:@selector(windowWillClose:)
            name:NSWindowWillCloseNotification object:ctx.window];
    objc_setAssociatedObject(ctx, &gCjguiPresentationReadbackKey, readback, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return readback;
}

static void CjguiObserveDrawablePresentation(CjguiPresentationSubmission submission,
    CjguiMacosPresentedScene expected, CjguiMacosPresentedSceneHistory *history,
    CjguiMacPresentedHitScene *hitScene, uint64_t terminalRequest, id<MTLDrawable> submitted,
    id<MTLDrawable> presented, CjguiPresentationReadback *readback, BOOL cadenceEnabled) {
    CjguiFrameCadenceRecord callback = submission.cadence;
    if (@available(macOS 10.15.4, *)) {
        if (presented) {
            callback.presentedRawAvailable = 1;
            callback.presentedTimeRaw = presented.presentedTime;
            callback.callbackDrawableAvailable = 1;
            callback.callbackDrawableID = presented.drawableID;
            callback.callbackDrawableLayer = CjguiPresentationDrawableLayer(presented);
            callback.callbackLayerAvailable = callback.callbackDrawableLayer != 0;
        }
    }
    const BOOL matches = presented && presented == submitted && callback.callbackLayerAvailable &&
        callback.callbackDrawableID == callback.submittedDrawableID &&
        callback.callbackDrawableLayer == callback.drawableLayer;
    const uint64_t actualTime = matches ? CjguiFrameCadenceHostNanoseconds(callback.presentedTimeRaw) : 0;
    if (cadenceEnabled) {
        CjguiFrameCadenceStore(callback, "presented", actualTime, YES);
        submission.cadence = callback;
        CjguiStorePresentationTrace((CjguiPresentationTraceRow){
            .submission = submission, .rawAvailable = callback.presentedRawAvailable,
            .rawTime = callback.presentedTimeRaw,
        }, matches ? "callback" : "callback_mismatch");
    }
    if (actualTime && history && CjguiPresentationLifetimeMatches(callback, expected.coordinate)) {
        expected.nanoseconds = actualTime;
        [history record:expected hitScene:hitScene];
    }
    // The existing first-frame gate accepts a callback terminal without a
    // positive time. It does not certify a drop or wait for diagnostic sampling.
    if (matches) {
        if (cadenceEnabled && callback.presentedTimeRaw == 0.0 &&
            ![readback holdDrawable:presented callback:callback]) {
            CjguiStorePresentationTrace((CjguiPresentationTraceRow){
                .submission = submission, .rawAvailable = YES, .rawTime = callback.presentedTimeRaw,
            }, "readback_unavailable");
        }
        CjguiRecordPresentedDrawableTerminal(callback.session, callback.generation, terminalRequest,
            actualTime ? 1u : 2u);
    }
}

CjguiInternalRendererStatus
cjgui_internal_renderer_present_clear(uint64_t session,
                                      const CjguiInternalRendererClearColor *color,
                                      CjguiInternalRendererFrameObservation *outObservation) {
    if (outObservation) {
        memset(outObservation, 0, sizeof(CjguiInternalRendererFrameObservation));
    }
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_present_clear(session, color, outObservation);
        });
        return status;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    if (ctx.composableSceneOverlay.acceptedPaintAcquisitionMode && ctx.publishingCommandSourceItems)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (ctx.closeRequested || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    if (ctx.selectionPaintTransferId &&
        ctx.selectionPaintPublishingScene != ctx.composableSceneVersion) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    CJGuiInternalMetalView *view = ctx.view;
    if (!view || view.invalidated || !view.metalLayer || !view.commandQueue) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    // Drawable acquisition consumes the view's prepared proof before submit.
    // Retain the proof for this invocation's final input ordering check.
    CjguiPreparedFrameResourceProof *projectionProof = ctx.composableScenePublishInProgress
        ? view.preparedFrameResourceProof : nil;

    double red = color ? color->red : 0.0;
    double green = color ? color->green : 0.0;
    double blue = color ? color->blue : 0.0;
    double alpha = color ? color->alpha : 1.0;
    if (ctx.windowBackgroundActualMode == 1) {
        red = 0.0; green = 0.0; blue = 0.0; alpha = 0.0;
    } else if (ctx.windowBackgroundRequestedMode == 1 || ctx.hasStagedWindowBackground) {
        uint32_t scheme = ctx.hasStagedWindowBackground &&
            ctx.stagedWindowBackgroundVersion == ctx.stagedComposableSceneVersion
                ? ctx.stagedWindowBackgroundColorScheme : ctx.windowBackgroundColorScheme;
        if (scheme == 1) { red = 0.94; green = 0.95; blue = 0.97; }
        else { red = 0.08; green = 0.16; blue = 0.20; }
        alpha = 1.0;
    }
    MTLClearColor clearColor = MTLClearColorMake(red, green, blue, alpha);

    @autoreleasepool {
        view.encodedImageTextures = [NSMutableArray array];
        @try {
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testStageBeginMicros = CjguiMonotonicMicros();
        view.testComposableNextDrawableMicros = 0;
        view.testComposableCommandBufferMicros = 0;
        view.testComposablePresentMicros = 0;
        view.testComposableCommitMicros = 0;
        view.testComposableReadbackWaitMicros = 0;
        view.testComposableReadbackWaited = 0;
#endif
        uint64_t sizeSpan = CjguiFrameCallBegin(ctx, 370);
        [view updateDrawableSize];
        CjguiFrameCallEnd(ctx, 370, sizeSpan);

#ifdef CJGUI_INTERNAL_TESTING
        uint64_t nextDrawableStarted = CjguiMonotonicMicros();
#endif
        BOOL leasedCandidate=ctx.composableScenePublishInProgress &&
            view.preparedFrameResourceProof.requiresDrawableLease;
        BOOL readyInteractionLease=!leasedCandidate && ctx.composableScenePublishInProgress &&
            CjguiDrawableSlotIdentityMatches(view.drawableAcquireSlot,ctx,0,ctx.composableSceneVersion) &&
            view.drawableAcquireSlot.state==2;
        BOOL leasedAcquisition=leasedCandidate ||
            ctx.composableSceneOverlay.acceptedPaintAcquisitionMode || readyInteractionLease;
        if (!leasedAcquisition) view.lastDrawableAcquireRequest=0;
        if (!leasedAcquisition) CjguiFrameCadenceEvent(ctx,"acquire_begin",view.frameIndex+1,0);
        uint64_t drawableSpan = CjguiFrameCallBegin(ctx, 371);
        id<CAMetalDrawable> drawable=nil;
        if (leasedCandidate) {
            CjguiPreparedFrameResourceProof *proof=view.preparedFrameResourceProof;
            CjguiDrawableLease *lease=(CjguiDrawableLease *)proof.drawableLease;
            if (!proof || !lease || proof.sessionToken!=ctx.rendererSessionToken ||
                proof.sessionGeneration!=ctx.sessionGeneration ||
                proof.sceneVersion!=ctx.composableSceneVersion ||
                !CjguiConsumeDrawableLease(ctx,lease,proof.preparationId,proof.sceneVersion,&drawable)) {
                CjguiFrameCallEnd(ctx,371,drawableSpan);
                return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
            }
            proof.drawableLease=nil;
            view.preparedFrameResourceProof=nil;
        } else if (ctx.composableSceneOverlay.acceptedPaintAcquisitionMode || readyInteractionLease) {
            uint64_t resourceProjection=readyInteractionLease ? ctx.composableSceneVersion : 0;
            CjguiDrawableLease *lease=CjguiRequestDrawableLease(ctx,0,resourceProjection);
            if (!lease || !CjguiConsumeDrawableLease(ctx,lease,0,resourceProjection,&drawable)) {
                CjguiFrameCallEnd(ctx,371,drawableSpan);
                return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
            }
        } else {
            // Existing direct/zero-deadline native callers and interaction-only
            // presentations keep their synchronous contract. The normal Cj
            // prepared-candidate seam explicitly requires the lease above.
            CjguiCancelPresentationReadback(ctx, "readback_superseded");
            drawable=CjguiNextDrawable(view.metalLayer);
        }
        CjguiFrameCallEnd(ctx, 371, drawableSpan);
        if (!leasedAcquisition) CjguiFrameCadenceEvent(ctx,"acquire_end",view.frameIndex+1,drawable ? 1 : 0);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableNextDrawableMicros = CjguiMonotonicMicros() - nextDrawableStarted;
#endif
        if (!drawable) {
            return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
        }
        CGSize drawableSize = drawable.texture ? CGSizeMake(drawable.texture.width, drawable.texture.height) : CGSizeZero;

#ifdef CJGUI_INTERNAL_TESTING
        uint64_t commandBufferStarted = CjguiMonotonicMicros();
#endif
        uint64_t bufferSpan = CjguiFrameCallBegin(ctx, 372);
        id<MTLCommandBuffer> commandBuffer = [view.commandQueue commandBuffer];
        CjguiFrameCallEnd(ctx, 372, bufferSpan);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableCommandBufferMicros = CjguiMonotonicMicros() - commandBufferStarted;
#endif
        if (!commandBuffer) {
            return CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE;
        }

        uint64_t encodeSpan = CjguiFrameCallBegin(ctx, 373);
        BOOL needsMultisampling = CjguiComposableSceneNeedsMultisampling(view.composableNodes);
        view.composableUsesMultisampling = needsMultisampling;
        BOOL hasEffectGroups = CjguiComposableSceneHasEffectGroups(view.composableNodes);
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *redrawnEffectTargets = [NSMutableArray array];
        if (hasEffectGroups) {
            CjguiInternalRendererStatus effectStatus = CjguiEncodeEffectGroupContents(
                view, commandBuffer, drawableSize, redrawnEffectTargets);
            if (effectStatus != CJGUI_INTERNAL_RENDERER_OK) return effectStatus;
        }
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *backdropScratch = [NSMutableArray array];
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *redrawnBackdrops = [NSMutableArray array];
        CjguiInternalBackdropOutcome backdropOutcome = {0};
        BOOL backdropEncoded = CjguiEncodeBackdrop(view, commandBuffer, drawableSize, clearColor,
                                                    backdropScratch, redrawnBackdrops, &backdropOutcome);
#ifdef CJGUI_INTERNAL_TESTING
        if (backdropEncoded && redrawnBackdrops.count > 0 && ctx.forcedComposableBackdropEncodeFailures > 0) {
            ctx.forcedComposableBackdropEncodeFailures--;
            backdropEncoded = NO;
        }
#endif
        if (!backdropEncoded) {
            backdropOutcome.mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
            backdropOutcome.reason = CJGUI_INTERNAL_BACKDROP_REASON_ENCODE_FAILED;
            // A partial replay/compute submission cannot be followed by the
            // main pass. Abandon it, including any foreground target writes,
            // and encode a fresh accepted frame with the declared unblurred
            // fallback. No abandoned target becomes a cache hit.
            for (CJGuiInternalComposableSceneNode *node in view.composableNodes)
                if (node.node.effectBackdropBlurRadiusPoints > 0) node.backdropTarget = nil;
            [backdropScratch removeAllObjects];
            [redrawnBackdrops removeAllObjects];
            // These encodes belonged only to the abandoned command buffer.
            [view.encodedImageTextures removeAllObjects];
#ifdef CJGUI_INTERNAL_TESTING
            view.testBackdropFallbackCount++;
#endif
            commandBuffer = [view.commandQueue commandBuffer];
            if (!commandBuffer) return CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE;
            [redrawnEffectTargets removeAllObjects];
            if (hasEffectGroups) {
                CjguiInternalRendererStatus fallbackStatus = CjguiEncodeEffectGroupContents(
                    view, commandBuffer, drawableSize, redrawnEffectTargets);
                if (fallbackStatus != CJGUI_INTERNAL_RENDERER_OK) return fallbackStatus;
            }
        }
#ifdef CJGUI_INTERNAL_TESTING
        if ((redrawnEffectTargets.count > 0 || redrawnBackdrops.count > 0) &&
            ctx.forcedComposableMainEncoderAfterEffectsFailures > 0) {
            ctx.forcedComposableMainEncoderAfterEffectsFailures--;
            return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        }
#endif
        id<MTLTexture> composableTarget = drawable.texture;
        if (needsMultisampling) {
            composableTarget = CjguiComposableMultisampleTarget(view, drawable.texture);
            if (!composableTarget) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        } else {
            // Release the private 4x attachment when the accepted scene no
            // longer contains vectors. The 1x pipelines remain lazily reused.
            view.composableMultisampleTexture = nil;
        }
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = composableTarget;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].resolveTexture = needsMultisampling ? drawable.texture : nil;
        pass.colorAttachments[0].storeAction = needsMultisampling ? MTLStoreActionMultisampleResolve : MTLStoreActionStore;
        pass.colorAttachments[0].clearColor = clearColor;
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableRenderSampleCount = needsMultisampling ? 4 : 1;
        uint64_t pixels = (uint64_t)drawable.texture.width * (uint64_t)drawable.texture.height;
        view.testComposableMultisampleAttachmentBytes = needsMultisampling && pixels <= UINT64_MAX / 16u ? pixels * 16u : 0;
#endif

        // Probe only a final, visible opaque colour. The scene can contain a
        // clipped row, alpha overlay or image whose centre does not identify
        // one deterministic output pixel; claiming otherwise produced the
        // resize-time scene_color_mismatch reported by the normal rule app.
        BOOL drawableReadbackEnabled = !view.metalLayer.framebufferOnly;
        BOOL shouldProbe = drawableReadbackEnabled && !view.readbackProbeCompleted && !view.readbackProbeTask;
        BOOL planProbe = drawableReadbackEnabled && (shouldProbe || !CjguiScrollKeepsImageProbe());
        CjguiComposableReadbackProbePoint sceneProbePoint = {0};
        CJGuiInternalComposableSceneNode *sceneProbeNode =
            (hasEffectGroups || !planProbe) ? nil : CjguiComposableSafeOpaqueProbeNode(
                ctx, view.composableNodes, view.bounds.size, drawableSize, &sceneProbePoint);
        BOOL sceneHasPotentialMetalDraw = planProbe && CjguiComposableSceneHasPotentialMetalDraw(ctx, view.composableNodes);
        MTLClearColor expectedReadbackColor = clearColor;
        if (sceneProbeNode) {
            CjguiInternalRendererComposableNode sceneValue = sceneProbeNode.node;
            expectedReadbackColor = MTLClearColorMake(sceneValue.fillRed, sceneValue.fillGreen, sceneValue.fillBlue, sceneValue.fillAlpha);
        }
        // A clear-only scene has a known central pixel. A scene that draws but
        // exposes no deterministic opaque point is rendered normally and
        // reported as a skipped diagnostic, not as either a false success or
        // a false rendering failure.
        BOOL readbackSkippedNoDeterministicScenePixel = !view.readbackProbeCompleted && !sceneProbeNode && sceneHasPotentialMetalDraw;
        // Retain the one-shot completion observation even when colour is not
        // derivable. It preserves the first-frame lifecycle fact without
        // manufacturing a pixel match or adding a repeating GPU wait.
        const NSUInteger readbackBytesPerRow = 256;
        id<MTLBuffer> readbackBuffer = nil;
        BOOL readbackBlitEncoded = NO;
        BOOL readbackCompleted = NO;
        BOOL readbackMatched = NO;
        BOOL readbackFailed = NO;
        const char *readbackDegradedReason = "none";
        BOOL readbackHasDegraded = NO;
        BOOL commandBufferWaited = NO;
        NSUInteger readbackSampleX = 0;
        NSUInteger readbackSampleY = 0;
#ifdef CJGUI_INTERNAL_TESTING
        BOOL testDrawablePixelRequested = ctx.testDrawablePixelPending;
        id<MTLBuffer> testDrawablePixelBuffer = nil;
        BOOL testDrawablePixelBlitEncoded = NO;
#endif

        if (shouldProbe) {
            readbackBuffer = [ctx.device newBufferWithLength:readbackBytesPerRow
                                                     options:MTLResourceStorageModeShared];
            if (!readbackBuffer) {
                readbackDegradedReason = "buffer_unavailable";
                readbackHasDegraded = YES;
                readbackFailed = YES;
            }
        }

        uint64_t encoderSpan = CjguiFrameCallBegin(ctx, 381);
        id<MTLRenderCommandEncoder> encoder =
            [commandBuffer renderCommandEncoderWithDescriptor:pass];
        CjguiFrameCallEnd(ctx, 381, encoderSpan);
        if (!encoder) {
            return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        }
#ifdef CJGUI_INTERNAL_TESTING
        uint64_t composableEncodeStarted = CjguiMonotonicMicros();
#endif
        BOOL diagnosticTiming = ctx.diagnosticTimingEnabled;
        uint64_t diagnosticEncodeStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        uint64_t sceneEncodeSpan = CjguiFrameCallBegin(ctx, 382);
        view.encodedInstalledRangeEditGeneration=0;
        BOOL composableEncoded = [view encodeComposableNodes:encoder
            drawableSize:drawableSize];
        CjguiFrameCallEnd(ctx, 382, sceneEncodeSpan);
        if (diagnosticTiming) ctx.diagnosticEncodeNanoseconds = CjguiSaturatingAddU64(
            ctx.diagnosticEncodeNanoseconds,
            CjguiDiagnosticMonotonicNanoseconds() - diagnosticEncodeStarted);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableEncoderCpuMicros = CjguiMonotonicMicros() - composableEncodeStarted;
#endif
        if (!composableEncoded) {
            [encoder endEncoding];
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        [encoder endEncoding];

        if (shouldProbe && readbackBuffer) {
            NSUInteger textureWidth = drawable.texture.width;
            NSUInteger textureHeight = drawable.texture.height;
            if (textureWidth == 0 || textureHeight == 0) {
                readbackDegradedReason = "empty_texture";
                readbackHasDegraded = YES;
                readbackFailed = YES;
            } else {
                id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
                if (!blit) {
                    readbackDegradedReason = "blit_encoder_unavailable";
                    readbackHasDegraded = YES;
                    readbackFailed = YES;
                } else {
                    NSUInteger sampleX = textureWidth / 2;
                    NSUInteger sampleY = textureHeight / 2;
                    if (sceneProbeNode) {
                        sampleX = MIN(textureWidth - 1, sceneProbePoint.sampleX);
                        sampleY = MIN(textureHeight - 1, sceneProbePoint.sampleY);
                    }
                    readbackSampleX = sampleX;
                    readbackSampleY = sampleY;
                    MTLOrigin origin = MTLOriginMake(sampleX, sampleY, 0);
                    MTLSize size = MTLSizeMake(1, 1, 1);
                    [blit copyFromTexture:drawable.texture
                              sourceSlice:0
                              sourceLevel:0
                             sourceOrigin:origin
                               sourceSize:size
                                 toBuffer:readbackBuffer
                        destinationOffset:0
                   destinationBytesPerRow:readbackBytesPerRow
                 destinationBytesPerImage:readbackBytesPerRow];
                    [blit endEncoding];
                    readbackBlitEncoded = YES;
                }
            }
        }

#ifdef CJGUI_INTERNAL_TESTING
        if (testDrawablePixelRequested) {
            NSUInteger textureWidth = drawable.texture.width;
            NSUInteger textureHeight = drawable.texture.height;
            if (textureWidth > 0 && textureHeight > 0 &&
                view.bounds.size.width > 0.0 && view.bounds.size.height > 0.0) {
                NSUInteger sampleX = MIN(textureWidth - 1, (NSUInteger)((CGFloat)ctx.testDrawablePixelX * (CGFloat)textureWidth / view.bounds.size.width));
                NSUInteger sampleY = MIN(textureHeight - 1, (NSUInteger)((CGFloat)ctx.testDrawablePixelY * (CGFloat)textureHeight / view.bounds.size.height));
                testDrawablePixelBuffer = [ctx.device newBufferWithLength:readbackBytesPerRow options:MTLResourceStorageModeShared];
                id<MTLBlitCommandEncoder> testBlit = testDrawablePixelBuffer ? [commandBuffer blitCommandEncoder] : nil;
                if (testBlit) {
                    [testBlit copyFromTexture:drawable.texture
                                  sourceSlice:0
                                  sourceLevel:0
                                 sourceOrigin:MTLOriginMake(sampleX, sampleY, 0)
                                   sourceSize:MTLSizeMake(1, 1, 1)
                                      toBuffer:testDrawablePixelBuffer
                             destinationOffset:0
                        destinationBytesPerRow:readbackBytesPerRow
                      destinationBytesPerImage:readbackBytesPerRow];
                    [testBlit endEncoding];
                    testDrawablePixelBlitEncoded = YES;
                }
            }
        }
#endif

        // Hold the exact scene resources through this command buffer's
        // completion. A subsequent Cangjie scene may remove or rebind an
        // image immediately, but the in-flight encoder still owns this
        // generation's texture until Metal signals completion. The captured
        // array contains only native copies, never a Cangjie pointer/handle.
        // Metal may keep a completed command buffer (and its completion block)
        // alive after signalling completion. Drop our strong texture owners in
        // that callback itself; waiting for command-buffer deallocation would
        // retain retired group generations beyond the GPU fence and exhaust
        // the bounded effect budget after repeated replacements.
        __block NSArray<CJGuiInternalComposableSceneNode *> *submittedComposableResources = [view.composableNodes copy];
        __block NSArray<id<MTLTexture>> *submittedImageTextures = [view.encodedImageTextures copy];
        __block NSArray<id<MTLTexture>> *submittedTextTextures =
            CjguiComposableTextTexturesInNodes(view.composableNodes);
        CjguiTextSubmissionCompletion *textCompletion = [[CjguiTextSubmissionCompletion alloc] init];
        // The node array above is shallow. A later accepted redraw can replace
        // effectTarget on the very same node object, so retain the exact target
        // generations this submission read or wrote, including cache hits.
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *usedEffectTargets = [NSMutableArray array];
        for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
            CJGuiInternalComposableEffectTarget *target = node.node.effectGroupPresent ? node.effectTarget : nil;
            if (target && ![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
            target = node.node.effectBackdropBlurRadiusPoints > 0 ? node.backdropTarget : nil;
            if (target && ![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
        }
        for (CJGuiInternalComposableEffectTarget *target in backdropScratch)
            if (![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedEffectTargets = [usedEffectTargets copy];
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *allWritten = [redrawnEffectTargets mutableCopy];
        [allWritten addObjectsFromArray:redrawnBackdrops];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedRedrawnEffects = [allWritten copy];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedRedrawnBackdrops = [redrawnBackdrops copy];
        const BOOL observeEffectResources = ctx.effectObservationEnabled;
        // Frame identity becomes a submission fact before commit.  The
        // completion block carries only scalars and returns to the main
        // thread before it looks up the session again; it never captures or
        // mutates a domain/controller object.  A slot token alone may be
        // reused after close, so the session generation rejects a late
        // completion from the retired instance.
        const uint64_t submittedFrameIndex = view.frameIndex + 1;
        const uint64_t submittedPresentationRequest = (leasedCandidate || readyInteractionLease)
            ? view.lastDrawableAcquireRequest : 0;
        const uint64_t submittedEffectSceneVersion = ctx.composableSceneVersion;
        const uint64_t submittedBackgroundRequestRevision =
            ctx.hasStagedWindowBackground && ctx.stagedWindowBackgroundVersion == ctx.composableSceneVersion
                ? ctx.stagedWindowBackgroundRequestRevision : ctx.windowBackgroundRequestRevision;
        const uint64_t submittedBackgroundEnvironmentRevision = ctx.windowBackgroundEnvironmentRevision;
        const uint64_t submittedBackgroundSceneVersion = ctx.composableSceneVersion;
        const uint64_t submissionGeneration = ctx.sessionGeneration;
        // The acquisition request is part of the submitted drawable identity:
        // a callback may only certify the exact request that produced this
        // frame, not a later lease reusing the same window/layer.
        const BOOL cadenceEnabled=CjguiFrameCadenceEnabled();
        CjguiFrameCadenceRecord cadenceMutable=cadenceEnabled
            ? CjguiFrameCadenceSnapshot(ctx,submittedFrameIndex) : (CjguiFrameCadenceRecord){0};
        cadenceMutable.session = session;
        cadenceMutable.generation = submissionGeneration;
        CjguiMacosPresentedSceneHistory *presentationHistory = nil;
        CjguiMacosPresentedScene expectedPresentation = {0};
        if (@available(macOS 10.15.4,*)) {
            uint64_t drawableId = drawable.drawableID;
            uint64_t layerId = (uint64_t)(uintptr_t)(__bridge void *)drawable.layer;
            cadenceMutable.submittedDrawableAvailable = drawable != nil;
            cadenceMutable.submittedDrawableID = drawableId;
            cadenceMutable.drawableLayer = layerId;
            if (submittedEffectSceneVersion && drawableId && layerId &&
                drawable.layer == view.metalLayer) {
                uint64_t generation = 0;
                uint64_t coordinate = cjgui_internal_renderer_coordinate_lifetime(session, &generation);
                if (coordinate && generation == submissionGeneration) {
                    presentationHistory = CjguiMacBeginPresentedSceneHistory(session, generation, coordinate, layerId);
                    expectedPresentation = (CjguiMacosPresentedScene){
                        .scene = submittedEffectSceneVersion, .frame = submittedFrameIndex,
                        .coordinate = coordinate, .layer = layerId, .drawable = drawableId,
                    };
                }
            }
        }
        const CjguiFrameCadenceRecord cadenceSubmission = cadenceMutable;
        const CjguiPresentationSubmission presentationSubmission = {
            .cadence = cadenceSubmission,
            .commandBuffer = cadenceEnabled ? (uint64_t)(uintptr_t)(__bridge void *)commandBuffer : 0,
            .surfaceID = cadenceEnabled ? CjguiDrawableSurfaceID(drawable.texture) : 0,
        };
        CjguiMacPresentedHitScene *presentedHitScene = presentationHistory && ctx.ownedTextSessionEnabled
            ? [[CjguiMacPresentedHitScene alloc] initWithNodes:view.composableNodes
                    textBindingEpoch:ctx.ownedTextSessionBindingEpoch]
            : nil;
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testEncodeEndMicros = CjguiMonotonicMicros();
        [commandBuffer addScheduledHandler:^(id<MTLCommandBuffer> scheduledBuffer) {
            (void)scheduledBuffer;
            const uint64_t when = CjguiMonotonicMicros();
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *live = CjguiLookupSession(session);
                if (!live || live.sessionGeneration != submissionGeneration) return;
                NSMutableArray<NSValue *> *history = live.testSubmissionTimelines;
                for (NSUInteger index = 0; index < history.count; index++) {
                    CjguiInternalRendererSubmissionTimeline value = {0};
                    [history[index] getValue:&value];
                    if (value.frameIndex != submittedFrameIndex || value.sessionGeneration != submissionGeneration) continue;
                    value.scheduledMicros = when;
                    history[index] = [NSValue valueWithBytes:&value objCType:@encode(CjguiInternalRendererSubmissionTimeline)];
                    break;
                }
            });
        }];
#endif
        [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completedBuffer) {
            if(cadenceEnabled) {
                CjguiFrameCadenceRecord completion=cadenceSubmission;
                completion.commandBufferTerminalKnown=1;
                completion.commandBufferStatus=(uint32_t)completedBuffer.status;
                completion.commandBufferErrorCode=(int64_t)completedBuffer.error.code;
                CjguiFrameCadenceStore(completion,"command_complete",0,NO);
                CjguiPresentationSubmission completed = presentationSubmission;
                completed.cadence = completion;
                CjguiStorePresentationTrace((CjguiPresentationTraceRow){.submission = completed}, "command_complete");
                CjguiFrameCadenceStore(completion,"gpu_begin",
                    CjguiFrameCadenceHostNanoseconds(completedBuffer.GPUStartTime),YES);
                CjguiFrameCadenceStore(completion,"gpu_end",
                    CjguiFrameCadenceHostNanoseconds(completedBuffer.GPUEndTime),YES);
            }
#ifdef CJGUI_INTERNAL_TESTING
            const uint64_t testCompletedMicros = CjguiMonotonicMicros();
#endif
            (void)submittedComposableResources;
            (void)submittedImageTextures;
            (void)submittedTextTextures;
            (void)submittedEffectTargets;
            const MTLCommandBufferStatus completionStatus = completedBuffer.status;
            CjguiEffectRecordFrameFinished(submittedEffectTargets, submittedRedrawnEffects,
                observeEffectResources, completionStatus, session, submissionGeneration, submittedFrameIndex);
            NSArray<CJGuiInternalComposableEffectTarget *> *failedRedrawnEffects =
                completionStatus == MTLCommandBufferStatusCompleted ? nil : submittedRedrawnEffects;
            submittedComposableResources = nil;
            submittedImageTextures = nil;
            submittedTextTextures = nil;
            submittedEffectTargets = nil;
            submittedRedrawnEffects = nil;
            submittedRedrawnBackdrops = nil;
            textCompletion.resourcesReleased = YES;
            if(CjguiFontLifetimeDebugEnabled())fprintf(stderr,"FONT_LIFE gpu_complete session=%llu generation=%llu frame=%llu status=%ld captures_released=1\n",
                (unsigned long long)session,(unsigned long long)submissionGeneration,(unsigned long long)submittedFrameIndex,(long)completionStatus);
            int64_t gpuDurationMicros = -1;
            if (completionStatus == MTLCommandBufferStatusCompleted) {
                if (@available(macOS 10.15, *)) {
                    const CFTimeInterval gpuStart = completedBuffer.GPUStartTime;
                    const CFTimeInterval gpuEnd = completedBuffer.GPUEndTime;
                    const double duration = (gpuEnd - gpuStart) * 1000000.0;
                    if (isfinite(gpuStart) && isfinite(gpuEnd) && gpuStart > 0.0 && gpuEnd >= gpuStart &&
                        isfinite(duration) && duration >= 0.0 && duration <= (double)LLONG_MAX) {
                        gpuDurationMicros = (int64_t)llround(duration);
                    }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *live = CjguiLookupSession(session);
                if (!live || live.destroyed || live.sessionGeneration != submissionGeneration) return;
                [live.submittedTextLedger removeFrame:submittedFrameIndex];
#ifdef CJGUI_INTERNAL_TESTING
                NSMutableArray<NSValue *> *history = live.testSubmissionTimelines;
                for (NSUInteger index = 0; index < history.count; index++) {
                    CjguiInternalRendererSubmissionTimeline value = {0};
                    [history[index] getValue:&value];
                    if (value.frameIndex != submittedFrameIndex || value.sessionGeneration != submissionGeneration) continue;
                    value.completedMicros = testCompletedMicros;
                    value.completionStatus = (int32_t)completionStatus;
                    history[index] = [NSValue valueWithBytes:&value objCType:@encode(CjguiInternalRendererSubmissionTimeline)];
                    break;
                }
#endif
                if (completionStatus != MTLCommandBufferStatusCompleted) {
                    CjguiRecordPresentedDrawableTerminal(session, submissionGeneration, submittedPresentationRequest, 2u);
                    for (CJGuiInternalComposableEffectTarget *target in failedRedrawnEffects)
                        target.invalidatedByGpuFailure = YES;
                }
                (void)[live.view.effectResources liveBytes];
                if (completionStatus == MTLCommandBufferStatusCompleted) {
                    if (submittedFrameIndex >= live.observedMetalCompletionFrameIndex) {
                        live.observedMetalCompletionFrameIndex = submittedFrameIndex;
                        live.observedMetalGpuDurationMicros = gpuDurationMicros;
                    }
                } else if (submittedFrameIndex >= live.observedMetalFailureFrameIndex) {
                    live.observedMetalFailureFrameIndex = submittedFrameIndex;
                }
                if (live.effectSubmittedFrameIndex == submittedFrameIndex &&
                    live.effectSubmittedSceneVersion == submittedEffectSceneVersion &&
                    live.effectCompletion == CJGUI_INTERNAL_BACKDROP_COMPLETION_PENDING) {
                    live.effectCompletion = completionStatus == MTLCommandBufferStatusCompleted
                        ? CJGUI_INTERNAL_BACKDROP_COMPLETION_SUCCEEDED
                        : CJGUI_INTERNAL_BACKDROP_COMPLETION_FAILED;
                }
                if (live.windowBackgroundSubmittedFrameIndex == submittedFrameIndex &&
                    live.windowBackgroundSubmittedRequestRevision == submittedBackgroundRequestRevision &&
                    live.windowBackgroundAcceptedSceneVersion == submittedBackgroundSceneVersion) {
                    live.windowBackgroundCompletion = completionStatus == MTLCommandBufferStatusCompleted ? 1u : 2u;
                    if (completionStatus != MTLCommandBufferStatusCompleted &&
                        live.windowBackgroundRequestedMode == CJGUI_INTERNAL_WINDOW_BACKGROUND_SYSTEM_CONTENT_AREA &&
                        live.windowBackgroundEnvironmentRevision == submittedBackgroundEnvironmentRevision) {
                        CjguiSetOpaqueWindowFallback(live);
                        live.windowBackgroundActualMode = 2;
                        live.windowBackgroundFallbackReason = 6;
                    }
                    live.windowBackgroundObservationRevision += 1;
                    CjguiPublishWindowBackgroundSnapshot(live);
                }
                CjguiPublishDiagnosticScalarSnapshot(live);
            });
        }];

#ifdef CJGUI_INTERNAL_TESTING
        if (ctx.testSubmitGateArmed) {
            ctx.testSubmitGateArmed = NO;
            ctx.testMidworkAStartMicros = CjguiMonotonicMicros();
            if (ctx.testMidworkArmed) {
                (void)cjgui_internal_renderer_test_release_midwork_composable_event(
                    ctx.rendererSessionToken);
            } else {
                // Test-only handoff: the public UDS client sends exactly one
                // request once the actual native submit gate has opened.
                const char *marker = getenv("CJGUI_TEST_PUBLIC_GATE_MARKER");
                if (marker && marker[0]) {
                    int markerFd = open(marker, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
                    if (markerFd >= 0) { (void)write(markerFd, "gate\n", 5); close(markerFd); }
                }
            }
            usleep(ctx.testSubmitGateHoldMicros);
            ctx.testMidworkAEndMicros = CjguiMonotonicMicros();
        }
        uint64_t presentStarted = CjguiMonotonicMicros();
#endif
        // This is encoded/submitted preparation evidence only. It is emitted
        // once for the exact installed transfer/proxy/selection after the
        // actual scene node and installed basis have both matched; drawable
        // presentation and external observation remain separate evidence.
        CjguiFrameCallEnd(ctx, 373, encodeSpan);
        // Every submission rejection is resolved before a presented handler or
        // the present itself exists. A refused buffer can no longer leave a
        // callback that later certifies a frame which was never submitted.
        if (ctx.composableScenePublishInProgress) {
            CjguiPresentInputDisposition disposition=CjguiPresentInputDispositionForProjectionOnMain(
                ctx,ctx.selectionTransferCapsule,projectionProof);
            if (disposition==CjguiPresentDispatchOriginalA)
                return CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING;
            if (disposition==CjguiPresentConflictedInput)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (!CjguiCandidateSelectionMaySubmitFrame(ctx)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t evidenceSpan = CjguiFrameCallBegin(ctx, 374);
        if (!ctx.selectionTransferCapsule.candidateSceneTransfer) {
            CjguiTraceSelectionDrawEncodedIfMatching(ctx, view, submittedFrameIndex);
            CjguiTraceAcceptedTextSurfaceEncoded(ctx, view, submittedFrameIndex);
        }
        CjguiFrameCallEnd(ctx, 374, evidenceSpan);
        // There is one callback for the exact committed drawable. Capture
        // both object identities weakly to avoid drawable -> callback cycles.
        __weak id<MTLDrawable> submittedDrawable = drawable;
        __weak CjguiPresentationReadback *presentationReadback = nil;
        if (cadenceEnabled && expectedPresentation.coordinate) {
            presentationReadback = CjguiBeginPresentationReadback(ctx, presentationSubmission,
                expectedPresentation, presentationHistory, presentedHitScene);
        }
        if (cadenceEnabled || presentationHistory || submittedPresentationRequest) {
            if (@available(macOS 10.15.4, *)) [drawable addPresentedHandler:^(id<MTLDrawable> presented) {
                CjguiObserveDrawablePresentation(presentationSubmission, expectedPresentation,
                    presentationHistory, presentedHitScene, submittedPresentationRequest, submittedDrawable,
                    presented, presentationReadback, cadenceEnabled);
            }];
        }
        // The final attachment (including every sample of an MSAA resolve)
        // was cleared across its full extent. Scene and image draws use
        // source-over alpha; the effect multiply pass preserves destination
        // alpha and its other passes also use source-over.
        const BOOL outputIsOpaque = clearColor.alpha == 1.0 &&
            drawable.layer == view.metalLayer &&
            CGSizeEqualToSize(drawableSize, view.metalLayer.drawableSize);
        if (view.metalLayer.opaque != outputIsOpaque)
            view.metalLayer.opaque = outputIsOpaque;
        uint64_t presentSpan = CjguiFrameCallBegin(ctx, 375);
        [commandBuffer presentDrawable:drawable];
        if (cadenceEnabled) {
            CjguiFrameCadenceStore(cadenceSubmission,"present_enqueued",0,NO);
            CjguiStorePresentationTrace((CjguiPresentationTraceRow){.submission = presentationSubmission},
                "present_enqueued");
        }
        CjguiFrameCallEnd(ctx, 375, presentSpan);
 #ifdef CJGUI_INTERNAL_TESTING
        view.testComposablePresentMicros = CjguiMonotonicMicros() - presentStarted;
 #endif
 #ifdef CJGUI_INTERNAL_TESTING
        uint64_t commitStarted = CjguiMonotonicMicros();
 #endif
        uint64_t retentionSpan = CjguiFrameCallBegin(ctx, 376);
        if (!ctx.submittedTextLedger) ctx.submittedTextLedger = [CjguiTextSubmissionLedger new];
        [ctx.submittedTextLedger recordTextures:submittedTextTextures fence:textCompletion frame:submittedFrameIndex];
        if (shouldProbe) {
            // The diagnostic belongs to this submitted frame, not to the
            // synchronous owner turn. Keep at most one probe per view and
            // publish its actual pixel result only after Metal completes.
            id probeTask = [NSObject new];
            id imageTag = view.readbackProbeImageTag;
            view.readbackProbeTask = probeTask;
            __weak CJGuiInternalMetalView *probeView = view;
            const CjguiInternalRendererComposableNode readbackSceneValue =
                sceneProbeNode ? sceneProbeNode.node : (CjguiInternalRendererComposableNode){0};
            const BOOL hasSceneProbe = sceneProbeNode != nil;
            const uint32_t readbackSceneIndex = sceneProbeNode ? sceneProbeNode.index : 0;
            const BOOL preparedReadbackFailed = readbackFailed;
            const BOOL preparedReadbackHasDegraded = readbackHasDegraded;
            const char *preparedReadbackDegradedReason = readbackDegradedReason;
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completedBuffer) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    CJGuiInternalSession *ctx = CjguiLookupSession(session);
                    CJGuiInternalMetalView *view = probeView;
                    if (!ctx || ctx.destroyed || ctx.sessionGeneration != submissionGeneration ||
                        !view || view.invalidated || ctx.view != view || view.readbackProbeTask != probeTask) return;
                    view.readbackProbeTask = nil;
                    // An image change invalidates only this diagnostic's
                    // publication. The older buffer remains retained until
                    // its own completion and cannot certify a newer image.
                    if (view.readbackProbeImageTag != imageTag) {
                        NSLog(@"cjgui: metal readback: frame=%llu result=stale_image",
                            (unsigned long long)submittedFrameIndex);
                        return;
                    }
                    BOOL readbackCompleted = NO, readbackMatched = NO;
                    BOOL readbackFailed = preparedReadbackFailed;
                    BOOL readbackHasDegraded = preparedReadbackHasDegraded;
                    const char *readbackDegradedReason = preparedReadbackDegradedReason;
                    if (readbackBlitEncoded && readbackBuffer) {
                        readbackCompleted = completedBuffer.status == MTLCommandBufferStatusCompleted;
                        if (readbackCompleted) {
                            const uint8_t *sample = (const uint8_t *)[readbackBuffer contents];
                            if (sample) {
                                uint8_t expectedBlue = CjguiColorChannelToByte(expectedReadbackColor.blue);
                                uint8_t expectedGreen = CjguiColorChannelToByte(expectedReadbackColor.green);
                                uint8_t expectedRed = CjguiColorChannelToByte(expectedReadbackColor.red);
                                uint8_t expectedAlpha = CjguiColorChannelToByte(expectedReadbackColor.alpha);
                                if (readbackSkippedNoDeterministicScenePixel) {
                                    readbackDegradedReason = "no_deterministic_scene_pixel";
                                    readbackHasDegraded = YES;
                                } else {
                                    readbackMatched = CjguiColorByteMatches(sample[0], expectedBlue) &&
                                                      CjguiColorByteMatches(sample[1], expectedGreen) &&
                                                      CjguiColorByteMatches(sample[2], expectedRed) &&
                                                      CjguiColorByteMatches(sample[3], expectedAlpha);
                                }
                                if (!readbackMatched && !readbackHasDegraded) {
                                    readbackDegradedReason = hasSceneProbe ? "scene_color_mismatch" : "clear_color_mismatch";
                                    readbackHasDegraded = YES;
                                    readbackFailed = YES;
                                    if (hasSceneProbe) {
                                        CjguiInternalRendererComposableNode sceneValue = readbackSceneValue;
                                        NSLog(@"cjgui: scene readback mismatch: node_index=%u node_id=%llu kind=%u logical=%.3f,%.3f drawable=%lux%lu sample=%lu,%lu node=%.0f,%.0f,%.0f,%.0f clip=%.0f,%.0f,%.0f,%.0f expected_bgra=%u,%u,%u,%u actual_bgra=%u,%u,%u,%u",
                                              readbackSceneIndex, (unsigned long long)sceneValue.nodeId, sceneValue.nodeKind,
                                              (double)sceneProbePoint.logicalX, (double)sceneProbePoint.logicalY,
                                              (unsigned long)drawable.texture.width, (unsigned long)drawable.texture.height,
                                              (unsigned long)readbackSampleX, (unsigned long)readbackSampleY,
                                              (double)sceneValue.x, (double)sceneValue.y, (double)sceneValue.width, (double)sceneValue.height,
                                              (double)sceneValue.clipX, (double)sceneValue.clipY,
                                              (double)sceneValue.clipWidth, (double)sceneValue.clipHeight,
                                              expectedBlue, expectedGreen, expectedRed, expectedAlpha,
                                              sample[0], sample[1], sample[2], sample[3]);
                                    }
                                }
                            } else {
                                readbackDegradedReason = "buffer_contents_unavailable";
                                readbackHasDegraded = YES;
                                readbackFailed = YES;
                            }
                        } else {
                            readbackDegradedReason = "command_buffer_not_completed";
                            readbackHasDegraded = YES;
                            readbackFailed = YES;
                        }
                    } else if (!readbackHasDegraded) {
                        readbackDegradedReason = "blit_not_encoded";
                        readbackHasDegraded = YES;
                        readbackFailed = YES;
                    }

                    NSLog(@"cjgui: metal readback: requested=true");
                    NSLog(@"cjgui: metal readback: command_buffer_completed=%s",
                          readbackCompleted ? "true" : "false");
                    NSLog(@"cjgui: metal readback: source=%s", readbackSkippedNoDeterministicScenePixel ? "none" :
                          (hasSceneProbe ? "composable_opaque_scene_probe" : "clear_color_probe"));
                    NSLog(@"cjgui: metal readback: pixel_match=%s", readbackSkippedNoDeterministicScenePixel ? "unavailable" :
                          (readbackMatched ? "true" : "false"));
                    NSLog(@"cjgui: metal readback: success=%s degraded=%s",
                          readbackMatched ? "true" : "false",
                          readbackHasDegraded ? readbackDegradedReason : "none");
                    view.readbackProbeCompleted = YES;
                    view.readbackProbeColorMatched = readbackMatched;

                    NSLog(@"cjgui: metal readback terminal: frame=%llu scene=%llu generation=%llu completed=%s matched=%s failed=%s",
                        (unsigned long long)submittedFrameIndex,(unsigned long long)submittedEffectSceneVersion,
                        (unsigned long long)submissionGeneration,readbackCompleted?"true":"false",
                        readbackMatched?"true":"false",readbackFailed?"true":"false");
                });
            }];
        }
        BOOL diagnosticCommitTiming = ctx.diagnosticTimingEnabled;
        uint64_t diagnosticSubmitStarted = diagnosticCommitTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        CjguiFrameCallEnd(ctx, 376, retentionSpan);
        uint64_t commitSpan = CjguiFrameCallBegin(ctx, 377);
        CjguiEffectRecordFrameSubmitting(submittedEffectTargets, observeEffectResources,
            session, submissionGeneration, submittedFrameIndex);
        if (observeEffectResources)
            [view.effectResources recordObservedPasses:redrawnEffectTargets.count];
        if (ctx.composableScenePublishInProgress) {
            ctx.firstFramePresentationRequest = submittedPresentationRequest;
            ctx.firstFramePresentationTerminal = 0;
        }
        [commandBuffer commit];
        if (cadenceEnabled) {
            CjguiFrameCadenceStore(cadenceSubmission, "commit", 0, NO);
            CjguiStorePresentationTrace((CjguiPresentationTraceRow){.submission = presentationSubmission},
                "commit");
        }
        CjguiFrameCallEnd(ctx, 377, commitSpan);
        if (view.encodedInstalledRangeEditGeneration)
            ctx.composableSceneOverlay.paintedInstalledRangeEditGeneration=
                view.encodedInstalledRangeEditGeneration;
        // This main-thread submission encoded the current accepted paint.
        // Consume its queued repaint only after commit. A failed submission
        // keeps the obligation; later input/publication can request a new one.
        ctx.composableSceneOverlay.acceptedScenePresentScheduled = NO;
        // A legacy submission can satisfy paint while an earlier A acquisition
        // is still in flight. Retire that obsolete request/Ready resource so it
        // cannot orphan the shared slot and starve the next prepared candidate.
        if (!leasedAcquisition && ctx.view.drawableAcquireSlot.preparationId==0)
            CjguiCancelDrawableSlot(ctx);
        if (@available(macOS 14.0, *))
            ctx.composableSceneOverlay.acceptedPaintDisplayLink.paused =
                !ctx.composableSceneOverlay.acceptedPaintBeforeTick;
        CjguiScheduleAcceptedTextPaintWake(ctx);
        if (diagnosticCommitTiming) ctx.diagnosticSubmitNanoseconds = CjguiSaturatingAddU64(
            ctx.diagnosticSubmitNanoseconds,
            CjguiDiagnosticMonotonicNanoseconds() - diagnosticSubmitStarted);
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testCommittedMicros = CjguiMonotonicMicros();
        CjguiInternalRendererSubmissionTimeline testTimeline = {0};
        testTimeline.sessionGeneration = submissionGeneration;
        testTimeline.sceneVersion = submittedEffectSceneVersion;
        testTimeline.frameIndex = submittedFrameIndex;
        testTimeline.stageBeginMicros = testStageBeginMicros;
        testTimeline.encodeEndMicros = testEncodeEndMicros;
        testTimeline.presentCallMicros = presentStarted;
        testTimeline.commitCallBeginMicros = commitStarted;
        testTimeline.commitCallMicros = testCommittedMicros;
        if (!ctx.testSubmissionTimelines) ctx.testSubmissionTimelines = [NSMutableArray array];
        [ctx.testSubmissionTimelines addObject:[NSValue valueWithBytes:&testTimeline
            objCType:@encode(CjguiInternalRendererSubmissionTimeline)]];
        if (ctx.testSubmissionTimelines.count > 8) [ctx.testSubmissionTimelines removeObjectAtIndex:0];
#endif
        uint64_t publicationSpan = CjguiFrameCallBegin(ctx, 378);
        ctx.effectSubmittedSceneVersion = submittedEffectSceneVersion;
        ctx.effectSubmittedFrameIndex = submittedFrameIndex;
        ctx.effectRequestedRadiusPoints = backdropOutcome.requestedRadiusPoints;
        ctx.effectMode = backdropOutcome.mode;
        ctx.effectFallbackReason = backdropOutcome.reason;
        ctx.effectCompletion = CJGUI_INTERNAL_BACKDROP_COMPLETION_PENDING;
        // No pre-commit exit may publish a reusable content generation. Metal
        // completion failure separately invalidates its written targets.
        for (CJGuiInternalComposableEffectTarget *target in redrawnEffectTargets)
            target.needsRedraw = NO;
        for (CJGuiInternalComposableEffectTarget *target in redrawnBackdrops)
            target.needsRedraw = NO;
        for (CJGuiInternalComposableEffectTarget *target in redrawnBackdrops)
            target.lastRedrawnFrameIndex = submittedFrameIndex;
        view.frameIndex = submittedFrameIndex;
        view.lastSubmittedDrawableSize = drawableSize;
        view.lastSubmittedPointSize = view.bounds.size;
        view.lastSubmittedContentsScale = view.metalLayer.contentsScale;
        ctx.lastSubmittedResizeVersion = ctx.resizeVersion;
        ctx.lastSubmittedSceneVersion = ctx.composableSceneVersion;
        ctx.windowBackgroundSubmittedFrameIndex = submittedFrameIndex;
        ctx.windowBackgroundSubmittedRequestRevision = submittedBackgroundRequestRevision;
        CjguiPublishWindowBackgroundSnapshot(ctx);
        CjguiPublishAcceptedEffectCache(view);
 #ifdef CJGUI_INTERNAL_TESTING
        view.testComposableCommitMicros = CjguiMonotonicMicros() - commitStarted;
 #endif


#ifdef CJGUI_INTERNAL_TESTING
        if (testDrawablePixelRequested) {
            if (!commandBufferWaited) {
 #ifdef CJGUI_INTERNAL_TESTING
                uint64_t readbackWaitStarted = CjguiMonotonicMicros();
 #endif
                [commandBuffer waitUntilCompleted];
 #ifdef CJGUI_INTERNAL_TESTING
                view.testComposableReadbackWaitMicros += CjguiMonotonicMicros() - readbackWaitStarted;
                view.testComposableReadbackWaited = 1;
 #endif
                commandBufferWaited = YES;
            }
            ctx.testDrawablePixelPending = NO;
            ctx.testDrawablePixelCompleted = NO;
            if (testDrawablePixelBlitEncoded && commandBuffer.status == MTLCommandBufferStatusCompleted) {
                const uint8_t *sample = (const uint8_t *)[testDrawablePixelBuffer contents];
                if (sample) {
                    ctx.testDrawablePixelBlue = sample[0];
                    ctx.testDrawablePixelGreen = sample[1];
                    ctx.testDrawablePixelRed = sample[2];
                    ctx.testDrawablePixelAlpha = sample[3];
                    ctx.testDrawablePixelCompleted = YES;
                }
            }
        }
#endif

        if (readbackCompleted) {
            ctx.observedMetalCompletionFrameIndex = view.frameIndex;
        }
        CGFloat scale = view.metalLayer.contentsScale;
        NSLog(@"cjgui: frame metadata: index=%llu drawable=%.0fx%.0f scale=%.2f pixel_format=%s clear_color=%.2f,%.2f,%.2f,%.2f submitted=true committed=unknown attempts=%llu success=true degraded=%s",
              (unsigned long long)view.frameIndex,
              (double)drawableSize.width,
              (double)drawableSize.height,
              (double)scale,
              "BGRA8Unorm",
              clearColor.red, clearColor.green, clearColor.blue, clearColor.alpha,
              (unsigned long long)view.frameIndex,
              readbackSkippedNoDeterministicScenePixel ? "no_deterministic_scene_pixel" :
              ((readbackFailed && readbackHasDegraded) ? readbackDegradedReason : "none"));

        if (view.frameIndex == 1) {
            NSLog(@"cjgui: first frame rendered");
        }

        if (outObservation) {
            outObservation->frameIndex = view.frameIndex;
            outObservation->drawableWidthPixels = (uint32_t)drawableSize.width;
            outObservation->drawableHeightPixels = (uint32_t)drawableSize.height;
            outObservation->contentsScale = scale;
            outObservation->readbackAttempted = shouldProbe ? 1 : 0;
            outObservation->readbackCompleted = readbackCompleted ? 1 : 0;
            outObservation->readbackColorMatched = readbackMatched ? 1 : 0;
        }

        CJGuiInternalComposableSceneOverlay *edge = ctx.composableSceneOverlay;
        if (edge.dragEdgeScrollActive && edge.pointerCaptureActive && edge.dragEdgeScrollPhase == 3 &&
            edge.dragEdgeSelectionTransfer && view.frameIndex > edge.dragEdgeSelectionAfterFrame &&
            ctx.installedRangeBasis.hasReceipt &&
            ctx.installedRangeBasis.selectionTransferId == edge.dragEdgeSelectionTransfer &&
            (!ctx.selectionPaintTransferId || ctx.selectionPaintTransferId == edge.dragEdgeSelectionTransfer)) {
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_PRESENTED gesture=%llu transfer=%llu frame=%llu after_frame=%llu before=3 after=0\n",
                    (unsigned long long)edge.pointerCaptureGestureEpoch,
                    (unsigned long long)edge.dragEdgeSelectionTransfer,
                    (unsigned long long)view.frameIndex,
                    (unsigned long long)edge.dragEdgeSelectionAfterFrame);
            edge.dragEdgeScrollPhase = 0;
            edge.dragEdgeSelectionTransfer = 0;
            CjguiFrameCadenceEvent(ctx,"selection_frame_complete",view.frameIndex,0);
            [edge scheduleDragEdgeScroll];
        }
        CjguiPublishDiagnosticScalarSnapshot(ctx);
        CjguiFrameCallEnd(ctx, 378, publicationSpan);
        if (shouldProbe && readbackFailed) {
            return CJGUI_INTERNAL_RENDERER_READBACK_FAILED;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
        } @finally {
            // Also runs on every pre-commit failure. No partial command may
            // retain image generations as if it had been submitted.
            view.encodedImageTextures = nil;
        }
    }
}
