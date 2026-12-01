#pragma once

#import "cjgui_macos_metal_view.h"
#import "cjgui_macos_frame_cadence.h"
#import <QuartzCore/CAMetalLayer.h>

@interface CjguiDrawableAcquireSlot : NSObject
@property(nonatomic, readonly, assign) uint32_t state; // 0 idle, 1 acquiring, 2 ready
@property(nonatomic, readonly, assign) uint64_t requestSequence;
@property(nonatomic, readonly, assign) uint64_t sessionToken;
@property(nonatomic, readonly, assign) uint64_t sessionGeneration;
@property(nonatomic, readonly, assign) uint64_t preparationId;
@property(nonatomic, readonly, assign) uint64_t projectionVersion;
@property(nonatomic, readonly, weak) CJGuiInternalMetalView *view;
@property(nonatomic, readonly, strong) CAMetalLayer *layer;
@property(nonatomic, readonly, strong) id<MTLDevice> device;
@property(nonatomic, readonly, assign) CGSize drawableSize;
@property(nonatomic, readonly, assign) MTLPixelFormat pixelFormat;
@property(nonatomic, readonly, strong) id<CAMetalDrawable> drawable;
@property(nonatomic, readonly, assign) BOOL cancelled;
@end

@interface CjguiDrawableLease : NSObject
@property(nonatomic, readonly, strong) CjguiDrawableAcquireSlot *slot;
@property(nonatomic, readonly, strong) id<CAMetalDrawable> drawable;
@property(nonatomic, readonly, assign) uint64_t requestSequence;
@property(nonatomic, readonly, assign) uint64_t sessionToken;
@property(nonatomic, readonly, assign) uint64_t sessionGeneration;
@property(nonatomic, readonly, assign) uint64_t preparationId;
@property(nonatomic, readonly, assign) uint64_t projectionVersion;
@property(nonatomic, readonly, assign) CGSize drawableSize;
@property(nonatomic, readonly, assign) MTLPixelFormat pixelFormat;
@end

typedef struct {
    uint64_t sequence, session, generation, preparation, projection;
    CGSize size;
    MTLPixelFormat format;
} CjguiDrawableAcquisitionRequest;

// Main records slot transitions synchronously. Only the completion function
// and the immutable request cross queues. The recorder context stays on main.
typedef struct {
    void (*record)(id context, const char *stage, CjguiDrawableAcquireSlot *slot, BOOL mainThread);
    CjguiFrameCadenceRecord (*snapshot)(id context, CjguiDrawableAcquireSlot *slot);
    void (*complete)(CjguiDrawableAcquireSlot *slot, CJGuiInternalMetalView *view,
        CAMetalLayer *layer, id<CAMetalDrawable> drawable, CjguiDrawableAcquisitionRequest request,
        uint64_t publicationThread, BOOL publicationMain);
} CjguiDrawableAcquisitionCallbacks;

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiIsMainThread(void);
CJGUI_MACOS_NATIVE_PRIVATE id<CAMetalDrawable> CjguiNextDrawable(CAMetalLayer *layer);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableSlotMatchesView(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalMetalView *view, uint64_t sessionToken, uint64_t generation,
    uint64_t preparationId, uint64_t projectionVersion);
CJGUI_MACOS_NATIVE_PRIVATE CjguiDrawableLease *CjguiRequestViewDrawable(CJGuiInternalMetalView *view,
    uint64_t sessionToken, uint64_t generation, uint64_t preparationId, uint64_t projectionVersion,
    id traceContext, const CjguiDrawableAcquisitionCallbacks *callbacks);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableRequestStillInFlight(CjguiDrawableAcquireSlot *slot,
    CjguiDrawableAcquisitionRequest request);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableMatchesAcquiredAsset(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalMetalView *view, CAMetalLayer *layer, id<CAMetalDrawable> drawable,
    CjguiDrawableAcquisitionRequest request);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDrawableLeaseMatchesView(CjguiDrawableLease *lease, CJGuiInternalMetalView *view,
    uint64_t sessionToken, uint64_t generation, uint64_t preparationId, uint64_t projectionVersion);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishReadyDrawable(CjguiDrawableAcquireSlot *slot, id<CAMetalDrawable> drawable);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiCancelInFlightDrawable(CjguiDrawableAcquireSlot *slot);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearDrawableSlot(CjguiDrawableAcquireSlot *slot);
#ifdef CJGUI_INTERNAL_TESTING
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTestCloseDrawableGateForLayer(CAMetalLayer *layer);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTestOpenDrawableGateAtOwnerWait(void);
#endif
