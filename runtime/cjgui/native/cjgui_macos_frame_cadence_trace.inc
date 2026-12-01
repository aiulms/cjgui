// Opt-in observation of renderer display cadence.

// Opt-in, bounded scalar timeline. No per-frame I/O, domain mutation, GPU wait,
// or retained drawable/session enters this observation. Host presentation time
// is distinct from callback arrival and command-buffer completion.
typedef struct {
    const char *stage;
    uint64_t time, observed, session, generation, gesture, scene, frame, transfer;
    uint64_t drawableRequest, drawableLayer, drawableThread;
    uint64_t submittedDrawableID, callbackDrawableID, callbackDrawableLayer;
    double presentedTimeRaw;
    uint8_t submittedDrawableAvailable, callbackDrawableAvailable, callbackLayerAvailable, presentedRawAvailable;
    uint32_t drawableWidth, drawableHeight, drawableFormat, drawableMain;
    int64_t anchor, focus, revision, requested, accepted;
    uint64_t auxiliary, dueMicros, clockMicros;
    uint32_t phase;
    uint8_t choiceKnown, valid;
    // Main-thread facts frozen at the event/submission, never queried from a
    // Metal callback. Known bits distinguish unavailable state from false.
    uint64_t windowNumber, viewWindowNumber, windowOcclusion;
    uint32_t visibilityKnown, windowFlags, screenNumber, presentFlags, maximumDrawables;
    double layerOpacity, layerWidth, layerHeight;
    uint32_t commandBufferTerminalKnown, commandBufferStatus;
    int64_t commandBufferErrorCode;
} CjguiFrameCadenceRecord;
enum {
    CjguiCadenceAppActive=1u, CjguiCadenceWindowKey=2u, CjguiCadenceWindowMain=4u,
    CjguiCadenceWindowVisible=8u, CjguiCadenceWindowMiniaturized=16u,
    CjguiCadenceWindowOnActiveSpace=32u, CjguiCadenceWindowHasScreen=64u,
    CjguiCadenceViewWindowMatches=128u, CjguiCadenceViewHasSuperview=256u,
    CjguiCadenceViewHidden=512u, CjguiCadenceViewLayerMatches=1024u,
    CjguiCadenceLayerHasSuperlayer=2048u, CjguiCadenceLayerHidden=4096u
};
enum { CjguiFrameCadenceCapacity = 65536 };
static CjguiFrameCadenceRecord *gCjguiFrameCadence;
static size_t gCjguiFrameCadenceCount, gCjguiFrameCadenceFlushed;
static uint64_t gCjguiFrameCadenceDropped;
static int gCjguiFrameCadenceFd = -1;
static pthread_mutex_t gCjguiFrameCadenceLock = PTHREAD_MUTEX_INITIALIZER;
static CjguiFrameCadenceRecord gCjguiFrameCadenceChoices[4]; // main-thread only

static void CjguiFlushFrameCadence(void) {
    if (gCjguiFrameCadenceFd < 0) return;
    pthread_mutex_lock(&gCjguiFrameCadenceLock);
    for (size_t i=gCjguiFrameCadenceFlushed; i<gCjguiFrameCadenceCount; ++i) {
        CjguiFrameCadenceRecord r=gCjguiFrameCadence[i];
        dprintf(gCjguiFrameCadenceFd,
            "CJGUI_CADENCE stage=%s time_ns=%llu observed_ns=%llu valid=%u seq=%zu session=%llu generation=%llu gesture=%llu scene=%llu frame=%llu transfer=%llu drawable_request=%llu drawable_layer=%llu drawable_thread=%llu drawable_size=%ux%u drawable_format=%u drawable_main=%u submit_drawable_available=%u submit_drawable_id=%llu callback_drawable_available=%u callback_drawable_id=%llu callback_layer_available=%u callback_drawable_layer=%llu presented_raw_available=%u presented_raw_seconds=%.17g choice_known=%u anchor=%lld focus=%lld revision=%lld requested=%lld accepted=%lld phase=%u auxiliary=%llu due_us=%llu snapshot_clock_us=%llu visibility_known=%u window=%llu view_window=%llu window_flags=%u occlusion=%llu screen=%u layer_opacity=%.6g layer_size=%.6gx%.6g present_flags=%u maximum_drawables=%u cb_terminal_known=%u cb_status=%u cb_error=%lld\n",
            r.stage,(unsigned long long)r.time,(unsigned long long)r.observed,r.valid,i,
            (unsigned long long)r.session,(unsigned long long)r.generation,
            (unsigned long long)r.gesture,(unsigned long long)r.scene,
            (unsigned long long)r.frame,(unsigned long long)r.transfer,
            (unsigned long long)r.drawableRequest,(unsigned long long)r.drawableLayer,
            (unsigned long long)r.drawableThread,r.drawableWidth,r.drawableHeight,
            r.drawableFormat,r.drawableMain,r.submittedDrawableAvailable,
            (unsigned long long)r.submittedDrawableID,r.callbackDrawableAvailable,
            (unsigned long long)r.callbackDrawableID,r.callbackLayerAvailable,
            (unsigned long long)r.callbackDrawableLayer,r.presentedRawAvailable,r.presentedTimeRaw,r.choiceKnown,
            (long long)r.anchor,(long long)r.focus,(long long)r.revision,
            (long long)r.requested,(long long)r.accepted,r.phase,(unsigned long long)r.auxiliary,
            (unsigned long long)r.dueMicros,(unsigned long long)r.clockMicros,
            r.visibilityKnown,(unsigned long long)r.windowNumber,
            (unsigned long long)r.viewWindowNumber,r.windowFlags,
            (unsigned long long)r.windowOcclusion,r.screenNumber,r.layerOpacity,r.layerWidth,r.layerHeight,
            r.presentFlags,r.maximumDrawables,r.commandBufferTerminalKnown,r.commandBufferStatus,
            (long long)r.commandBufferErrorCode);
    }
    gCjguiFrameCadenceFlushed=gCjguiFrameCadenceCount;
    dprintf(gCjguiFrameCadenceFd,"CJGUI_CADENCE_END count=%zu dropped=%llu capacity=%u\n",
        gCjguiFrameCadenceCount,(unsigned long long)gCjguiFrameCadenceDropped,CjguiFrameCadenceCapacity);
    pthread_mutex_unlock(&gCjguiFrameCadenceLock);
}
static BOOL CjguiFrameCadenceEnabled(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *path=getenv("CJGUI_FRAME_CADENCE_TRACE_PATH");
        if (!path || path[0]!='/') return;
        int fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
        if(fd<0) return;
        gCjguiFrameCadence=calloc(CjguiFrameCadenceCapacity,sizeof(CjguiFrameCadenceRecord));
        if(!gCjguiFrameCadence) { close(fd); return; }
        gCjguiFrameCadenceFd=fd;
        atexit(CjguiFlushFrameCadence);
    });
    return gCjguiFrameCadenceFd>=0;
}
static CjguiFrameCadenceRecord CjguiFrameCadenceSnapshot(CJGuiInternalSession *ctx,uint64_t frame) {
    CjguiFrameCadenceRecord r={0};
    if(!ctx) return r;
    r.session=ctx.rendererSessionToken; r.generation=ctx.sessionGeneration;
    r.drawableRequest=ctx.view.lastDrawableAcquireRequest;
    r.drawableLayer=(uint64_t)(uintptr_t)(__bridge void *)ctx.view.metalLayer;
    r.drawableWidth=(uint32_t)MAX(0.0,ctx.view.metalLayer.drawableSize.width);
    r.drawableHeight=(uint32_t)MAX(0.0,ctx.view.metalLayer.drawableSize.height);
    r.drawableFormat=(uint32_t)ctx.view.metalLayer.pixelFormat;
    if(r.session>0 && r.session<=4) {
        CjguiFrameCadenceRecord c=gCjguiFrameCadenceChoices[r.session-1];
        if(c.generation==r.generation) {
            r.anchor=c.anchor;r.focus=c.focus;r.revision=c.revision;r.choiceKnown=c.choiceKnown;
        }
    }
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    r.gesture=o.pointerCaptureGestureEpoch; r.scene=ctx.composableSceneVersion;r.frame=frame;
    r.transfer=ctx.selectionTransferCapsule.transferId;
    r.requested=o.dragEdgeScrollExpectedOffset;r.accepted=o.dragEdgeLastAcceptedOffset;
    r.phase=o.dragEdgeScrollPhase;
    r.dueMicros=o.dragEdgeScrollDeadlineMicros;r.clockMicros=CjguiCaretBlinkClockMicros();
    if (CjguiIsMainThread()) {
        NSWindow *window=ctx.window;
        CJGuiInternalMetalView *view=ctx.view;
        CAMetalLayer *layer=view.metalLayer;
        if (window) {
            r.visibilityKnown|=1u;r.windowNumber=(uint64_t)window.windowNumber;
            r.windowOcclusion=(uint64_t)window.occlusionState;
            if (ctx.app.isActive) r.windowFlags|=CjguiCadenceAppActive;
            if (window.isKeyWindow) r.windowFlags|=CjguiCadenceWindowKey;
            if (window.isMainWindow) r.windowFlags|=CjguiCadenceWindowMain;
            if (window.isVisible) r.windowFlags|=CjguiCadenceWindowVisible;
            if (window.isMiniaturized) r.windowFlags|=CjguiCadenceWindowMiniaturized;
            if (window.isOnActiveSpace) r.windowFlags|=CjguiCadenceWindowOnActiveSpace;
            if (window.screen) {
                r.windowFlags|=CjguiCadenceWindowHasScreen;
                r.screenNumber=[window.screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
            }
        }
        if (view) {
            r.visibilityKnown|=2u;r.viewWindowNumber=(uint64_t)view.window.windowNumber;
            if (window && view.window==window) r.windowFlags|=CjguiCadenceViewWindowMatches;
            if (view.superview) r.windowFlags|=CjguiCadenceViewHasSuperview;
            if (view.isHiddenOrHasHiddenAncestor) r.windowFlags|=CjguiCadenceViewHidden;
            if (layer && view.layer==layer) r.windowFlags|=CjguiCadenceViewLayerMatches;
        }
        if (layer) {
            r.visibilityKnown|=4u;r.layerOpacity=layer.opacity;
            r.layerWidth=layer.bounds.size.width;r.layerHeight=layer.bounds.size.height;
            if (layer.superlayer) r.windowFlags|=CjguiCadenceLayerHasSuperlayer;
            if (layer.hidden) r.windowFlags|=CjguiCadenceLayerHidden;
            // Read actual settings. Observation never changes presentation policy.
            if (layer.presentsWithTransaction) r.presentFlags|=1u;
            if (layer.displaySyncEnabled) r.presentFlags|=2u;
            if (layer.allowsNextDrawableTimeout) r.presentFlags|=4u;
            if (layer.framebufferOnly) r.presentFlags|=8u;
            r.maximumDrawables=(uint32_t)layer.maximumDrawableCount;
        }
    }
    return r;
}
static uint64_t CjguiFrameCadenceHostNanoseconds(CFTimeInterval seconds) {
    double ns=seconds*1e9;
    return isfinite(ns) && ns>0 && ns<(double)UINT64_MAX ? (uint64_t)llround(ns) : 0;
}
static void CjguiFrameCadenceStore(CjguiFrameCadenceRecord r,const char *stage,uint64_t actual,BOOL hostTime) {
    // Metal host times use mach_absolute_time, as do original input and owner
    // trace timestamps. The continuous diagnostic clock includes sleep time.
    r.stage=stage;r.observed=CjguiOwnerTraceNanoseconds();
    r.time=hostTime ? actual : r.observed;r.valid=r.time>0;
    pthread_mutex_lock(&gCjguiFrameCadenceLock);
    if(gCjguiFrameCadenceCount<CjguiFrameCadenceCapacity)
        gCjguiFrameCadence[gCjguiFrameCadenceCount++]=r;
    else gCjguiFrameCadenceDropped++;
    pthread_mutex_unlock(&gCjguiFrameCadenceLock);
}
static void CjguiFrameCadenceEvent(CJGuiInternalSession *ctx,const char *stage,uint64_t frame,uint64_t auxiliary) {
    if(!CjguiFrameCadenceEnabled()) return;
    CjguiFrameCadenceRecord r=CjguiFrameCadenceSnapshot(ctx,frame);r.auxiliary=auxiliary;
    CjguiFrameCadenceStore(r,stage,0,NO);
}
static void CjguiFrameCadenceWindowEvent(CJGuiInternalSession *ctx,uint64_t reason) {
    if (!CjguiFrameCadenceEnabled() || !CjguiIsMainThread()) return;
    CjguiFrameCadenceEvent(ctx,"window_state",ctx.view.frameIndex,reason);
}
static CjguiFrameCadenceRecord CjguiFrameCadenceDrawableSnapshot(CJGuiInternalSession *ctx,
    CjguiDrawableAcquireSlot *slot) {
    // A resource request is not a submitted frame. Its sequence has a separate
    // key, carried into the eventual actual frame by lastDrawableAcquireRequest.
    CjguiFrameCadenceRecord r=ctx.rendererSessionToken==slot.sessionToken &&
        ctx.sessionGeneration==slot.sessionGeneration
        ? CjguiFrameCadenceSnapshot(ctx,0) : (CjguiFrameCadenceRecord){0};
    r.session=slot.sessionToken;r.generation=slot.sessionGeneration;
    r.drawableRequest=slot.requestSequence;
    r.drawableLayer=(uint64_t)(uintptr_t)(__bridge void *)slot.layer;
    r.drawableWidth=(uint32_t)MAX(0.0,slot.drawableSize.width);
    r.drawableHeight=(uint32_t)MAX(0.0,slot.drawableSize.height);
    r.drawableFormat=(uint32_t)slot.pixelFormat;
    return r;
}
static void CjguiFrameCadenceDrawableEvent(CJGuiInternalSession *ctx, const char *stage,
    CjguiDrawableAcquireSlot *slot, uint64_t workerThread, BOOL mainThread) {
    if (!ctx || !slot || !CjguiFrameCadenceEnabled()) return;
    CjguiFrameCadenceRecord r=CjguiFrameCadenceDrawableSnapshot(ctx,slot);
    r.drawableThread=workerThread;r.drawableMain=mainThread?1u:0u;
    CjguiFrameCadenceStore(r,stage,0,NO);
}
