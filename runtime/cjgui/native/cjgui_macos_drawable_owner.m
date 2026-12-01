#import "cjgui_macos_drawable_owner.h"
#import "cjgui_internal_renderer.h"
#include <pthread.h>

@interface CjguiDrawableAcquireSlot ()
@property(nonatomic, assign) uint32_t state; // 0 idle, 1 acquiring, 2 ready
@property(nonatomic, assign) uint64_t requestSequence;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t preparationId;
@property(nonatomic, assign) uint64_t projectionVersion;
@property(nonatomic, weak) CJGuiInternalMetalView *view;
@property(nonatomic, strong) CAMetalLayer *layer;
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, assign) CGSize drawableSize;
@property(nonatomic, assign) MTLPixelFormat pixelFormat;
@property(nonatomic, strong) id<CAMetalDrawable> drawable;
@property(nonatomic, assign) BOOL cancelled;
@end
@implementation CjguiDrawableAcquireSlot
@end

@interface CjguiDrawableLease ()
@property(nonatomic, strong) CjguiDrawableAcquireSlot *slot;
@property(nonatomic, strong) id<CAMetalDrawable> drawable;
@property(nonatomic, assign) uint64_t requestSequence;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t preparationId;
@property(nonatomic, assign) uint64_t projectionVersion;
@property(nonatomic, assign) CGSize drawableSize;
@property(nonatomic, assign) MTLPixelFormat pixelFormat;
@end
@implementation CjguiDrawableLease
@end

static uint64_t gCjguiDrawableRequestSequence = 1;
#ifdef CJGUI_INTERNAL_TESTING
static pthread_mutex_t gCjguiTestDrawableGateLock=PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCjguiTestDrawableGateCondition=PTHREAD_COND_INITIALIZER;
static BOOL gCjguiTestDrawableGateClosed=NO;
static uint64_t gCjguiTestDrawableGateEntries=0;
static CAMetalLayer *gCjguiTestDrawableGateLayer;
static BOOL gCjguiTestDrawableGateOpenAtOwnerWait;
static uint64_t gCjguiTestDrawableGateOwnerWaitOpens;
void cjgui_internal_renderer_test_drawable_gate_open_on_owner_wait(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateOpenAtOwnerWait=YES;gCjguiTestDrawableGateOwnerWaitOpens=0;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
uint64_t cjgui_internal_renderer_test_drawable_gate_owner_wait_opens(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    uint64_t value=gCjguiTestDrawableGateOwnerWaitOpens;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);return value;
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTestCloseDrawableGateForLayer(CAMetalLayer *layer) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateClosed=YES;gCjguiTestDrawableGateEntries=0;
    gCjguiTestDrawableGateLayer=layer;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
void cjgui_internal_renderer_test_drawable_gate_close(void) {
    CjguiTestCloseDrawableGateForLayer(nil);
}
uint64_t cjgui_internal_renderer_test_drawable_gate_entries(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    uint64_t result=gCjguiTestDrawableGateEntries;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);return result;
}
void cjgui_internal_renderer_test_drawable_gate_open(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateClosed=NO;
    gCjguiTestDrawableGateLayer=nil;
    pthread_cond_broadcast(&gCjguiTestDrawableGateCondition);
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTestOpenDrawableGateAtOwnerWait(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    BOOL open=gCjguiTestDrawableGateOpenAtOwnerWait && gCjguiTestDrawableGateClosed;
    gCjguiTestDrawableGateOpenAtOwnerWait=NO;
    if(open)gCjguiTestDrawableGateOwnerWaitOpens++;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
    if(open)cjgui_internal_renderer_test_drawable_gate_open();
}
#endif
CJGUI_MACOS_NATIVE_PRIVATE id<CAMetalDrawable> CjguiNextDrawable(CAMetalLayer *layer) {
#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    if (gCjguiTestDrawableGateClosed &&
        (!gCjguiTestDrawableGateLayer || gCjguiTestDrawableGateLayer==layer)) {
        if (gCjguiTestDrawableGateEntries<UINT64_MAX) gCjguiTestDrawableGateEntries++;
        pthread_cond_broadcast(&gCjguiTestDrawableGateCondition);
        while (gCjguiTestDrawableGateClosed &&
            (!gCjguiTestDrawableGateLayer || gCjguiTestDrawableGateLayer==layer))
            pthread_cond_wait(&gCjguiTestDrawableGateCondition,&gCjguiTestDrawableGateLock);
    }
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
#endif
    return [layer nextDrawable];
}
static dispatch_queue_t CjguiDrawableAcquireQueue(CJGuiInternalMetalView *view) {
    // Called only by main-thread slot admission. Queue lifetime follows the
    // view, while an enqueued worker owns only its layer/slot and frozen ids.
    if (!view.drawableAcquireQueue)
        view.drawableAcquireQueue=dispatch_queue_create("cjgui.metal-drawable-acquire",DISPATCH_QUEUE_SERIAL);
    return view.drawableAcquireQueue;
}
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableSlotMatchesView(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalMetalView *view, uint64_t sessionToken, uint64_t generation,
    uint64_t preparationId, uint64_t projectionVersion) {
    return slot && slot.sessionToken == sessionToken && slot.sessionGeneration == generation &&
        slot.view == view && slot.layer == view.metalLayer && slot.device == view.device &&
        slot.preparationId == preparationId && slot.projectionVersion == projectionVersion &&
        CGSizeEqualToSize(slot.drawableSize, view.metalLayer.drawableSize) &&
        slot.pixelFormat == view.metalLayer.pixelFormat;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearDrawableSlot(CjguiDrawableAcquireSlot *slot) {
    if (!slot) return;
    slot.state=0;slot.requestSequence=0;slot.sessionToken=0;slot.sessionGeneration=0;
    slot.preparationId=0;slot.projectionVersion=0;slot.view=nil;slot.layer=nil;slot.device=nil;
    slot.drawable=nil;slot.drawableSize=CGSizeZero;slot.pixelFormat=MTLPixelFormatInvalid;
    slot.cancelled=NO;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableRequestStillInFlight(CjguiDrawableAcquireSlot *slot,
    CjguiDrawableAcquisitionRequest request) {
    return slot.state == 1 && slot.requestSequence == request.sequence &&
        slot.sessionToken == request.session && slot.sessionGeneration == request.generation &&
        slot.preparationId == request.preparation && slot.projectionVersion == request.projection;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableMatchesAcquiredAsset(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalMetalView *view, CAMetalLayer *layer, id<CAMetalDrawable> drawable,
    CjguiDrawableAcquisitionRequest request) {
    return view && !view.invalidated && view.metalLayer == layer && view.device == slot.device &&
        layer.device == slot.device && CGSizeEqualToSize(view.metalLayer.drawableSize, request.size) &&
        view.metalLayer.pixelFormat == request.format && drawable && drawable.texture &&
        drawable.texture.width == (NSUInteger)request.size.width &&
        drawable.texture.height == (NSUInteger)request.size.height;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableLeaseMatchesView(CjguiDrawableLease *lease, CJGuiInternalMetalView *view,
    uint64_t sessionToken, uint64_t generation, uint64_t preparationId, uint64_t projectionVersion) {
    return lease.sessionToken == sessionToken && lease.sessionGeneration == generation &&
        lease.preparationId == preparationId && lease.projectionVersion == projectionVersion && view &&
        CjguiDrawableSlotMatchesView(lease.slot, view, sessionToken, generation, preparationId, projectionVersion) &&
        lease.slot.state == 2 && lease.slot.requestSequence == lease.requestSequence &&
        lease.slot.drawable == lease.drawable && lease.drawable;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishReadyDrawable(CjguiDrawableAcquireSlot *slot, id<CAMetalDrawable> drawable) {
    slot.drawable = drawable;
    slot.state = 2;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiCancelInFlightDrawable(CjguiDrawableAcquireSlot *slot) {
    slot.cancelled = YES;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiDrawableLease *CjguiRequestViewDrawable(CJGuiInternalMetalView *view,
    uint64_t sessionToken, uint64_t generation, uint64_t preparationId, uint64_t projectionVersion,
    id traceContext, const CjguiDrawableAcquisitionCallbacks *callbacks) {
    CjguiDrawableAcquireSlot *slot=view.drawableAcquireSlot;
    if (!slot) { slot=[CjguiDrawableAcquireSlot new];view.drawableAcquireSlot=slot; }
    if (slot.state==2) {
        if (!CjguiDrawableSlotMatchesView(slot, view, sessionToken, generation, preparationId, projectionVersion)) {
            // A different consumer may own the one Ready drawable. It is not
            // stolen; the exact owner either consumes or retires it.
            if ((slot.preparationId==0 && (preparationId!=0 ||
                 (projectionVersion!=0 && slot.projectionVersion!=projectionVersion))) ||
                slot.sessionToken!=sessionToken ||
                slot.sessionGeneration!=generation || slot.view!=view ||
                slot.layer!=view.metalLayer || slot.device!=view.device ||
                !CGSizeEqualToSize(slot.drawableSize,view.metalLayer.drawableSize) ||
                slot.pixelFormat!=view.metalLayer.pixelFormat) {
                callbacks->record(traceContext, "acquire_drop", slot, CjguiIsMainThread());
                CjguiClearDrawableSlot(slot);
            }
            if (slot.state!=0) return nil;
        }
        if (slot.state==2) {
            CjguiDrawableLease *lease=[CjguiDrawableLease new];
            lease.slot=slot;lease.drawable=slot.drawable;lease.requestSequence=slot.requestSequence;
            lease.sessionToken=slot.sessionToken;lease.sessionGeneration=slot.sessionGeneration;
            lease.preparationId=slot.preparationId;lease.projectionVersion=slot.projectionVersion;
            lease.drawableSize=slot.drawableSize;lease.pixelFormat=slot.pixelFormat;
            return lease;
        }
    }
    if (slot.state==1) {
        if ((slot.preparationId==0 && (preparationId!=0 ||
             (projectionVersion!=0 && slot.projectionVersion!=projectionVersion))) ||
            slot.sessionToken!=sessionToken || slot.sessionGeneration!=generation ||
            slot.view!=view || slot.layer!=view.metalLayer || slot.device!=view.device ||
            !CGSizeEqualToSize(slot.drawableSize,view.metalLayer.drawableSize) ||
            slot.pixelFormat!=view.metalLayer.pixelFormat) slot.cancelled=YES;
        return nil;
    }
    if (!gCjguiDrawableRequestSequence || gCjguiDrawableRequestSequence==UINT64_MAX) return nil;
    slot.state=1;slot.requestSequence=gCjguiDrawableRequestSequence++;
    slot.sessionToken=sessionToken;slot.sessionGeneration=generation;
    slot.preparationId=preparationId;slot.projectionVersion=projectionVersion;
    slot.view=view;slot.layer=view.metalLayer;slot.device=view.device;slot.drawableSize=view.metalLayer.drawableSize;
    slot.pixelFormat=view.metalLayer.pixelFormat;slot.cancelled=NO;
    callbacks->record(traceContext, "acquire_request", slot, YES);
    CjguiDrawableAcquisitionRequest request = {
        .sequence = slot.requestSequence, .session = slot.sessionToken, .generation = slot.sessionGeneration,
        .preparation = slot.preparationId, .projection = slot.projectionVersion,
        .size = slot.drawableSize, .format = slot.pixelFormat,
    };
    CAMetalLayer *layer = slot.layer;
    __weak CJGuiInternalMetalView *weakView = view;
    const BOOL observeAcquisition = CjguiFrameCadenceEnabled();
    const CjguiFrameCadenceRecord acquisition = observeAcquisition ? callbacks->snapshot(traceContext, slot)
        : (CjguiFrameCadenceRecord){0};
    void (*complete)(CjguiDrawableAcquireSlot *, CJGuiInternalMetalView *, CAMetalLayer *,
        id<CAMetalDrawable>, CjguiDrawableAcquisitionRequest, uint64_t, BOOL) = callbacks->complete;
    dispatch_async(CjguiDrawableAcquireQueue(view), ^{
        @autoreleasepool {
            uint64_t workerThread = 0;
            (void)pthread_threadid_np(NULL, &workerThread);
            CjguiFrameCadenceRecord workerRecord = acquisition;
            workerRecord.drawableThread = workerThread;
            workerRecord.drawableMain = CjguiIsMainThread() ? 1u : 0u;
            if (observeAcquisition) CjguiFrameCadenceStore(workerRecord, "acquire_worker_begin", 0, NO);
            id<CAMetalDrawable> drawable = CjguiNextDrawable(layer);
            if (observeAcquisition) CjguiFrameCadenceStore(workerRecord, "acquire_worker_end", 0, NO);
            dispatch_async(dispatch_get_main_queue(), ^{
                uint64_t publicationThread = 0;
                if (observeAcquisition) (void)pthread_threadid_np(NULL, &publicationThread);
                const BOOL publicationMain = CjguiIsMainThread();
                CJGuiInternalMetalView *liveView = weakView;
                complete(slot, liveView, layer, drawable, request, publicationThread, publicationMain);
            });
        }
    });
    return nil;
}
