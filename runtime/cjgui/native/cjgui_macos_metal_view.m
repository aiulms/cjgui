#import "cjgui_macos_metal_view.h"
#import "cjgui_macos_owner_trace.h"

#include <math.h>

// Owns the layer and drawable geometry of one window. The session supplies
// coordinate lifetime and the scene encoder. Invalidation still drops the
// accepted graph before removing AppKit/Metal attachment and pipeline caches.

@implementation CJGuiInternalMetalView

- (CGFloat)currentBackingScale {
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testBackingScaleOverride > 0.0) return self.testBackingScaleOverride;
#endif
    return self.window ? self.window.backingScaleFactor : NSScreen.mainScreen.backingScaleFactor;
}

- (instancetype)initWithFrame:(NSRect)frame
                       device:(id<MTLDevice>)device
                 commandQueue:(id<MTLCommandQueue>)commandQueue {
    self = [super initWithFrame:frame];
    if (!self || !device || !commandQueue) {
        return nil;
    }

    self.wantsLayer = YES;
    self.device = device;
    self.commandQueue = commandQueue;
    self.effectGroupCache = [NSMutableDictionary dictionary];
    self.backdropCache = [NSMutableDictionary dictionary];
    self.effectTargetLedger = [NSHashTable weakObjectsHashTable];
    self.effectPipelines = [NSMutableDictionary dictionary];

    self.metalLayer = [CAMetalLayer layer];
    if (!self.metalLayer) {
        return nil;
    }

    self.metalLayer.device = self.device;
    self.metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    // Readback probe requires a blit-readable drawable.
    self.metalLayer.framebufferOnly = NO;
    self.metalLayer.opaque = NO;
    self.metalLayer.backgroundColor = NSColor.clearColor.CGColor;
    self.metalLayer.contentsScale = [self currentBackingScale];
    self.layer = self.metalLayer;
    [self updateDrawableSize];

    return self;
}

- (void)setFrameSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.frame.size,newSize);
    [super setFrameSize:newSize];
    [self updateDrawableSize];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setFrameOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.frame.origin,newOrigin);
    [super setFrameOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setBoundsOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.bounds.origin,newOrigin);
    [super setBoundsOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setBoundsSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.bounds.size,newSize);
    [super setBoundsSize:newSize];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setFrame:(NSRect)newFrame {
    BOOL changed=!NSEqualRects(self.frame,newFrame);
    [super setFrame:newFrame];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setBounds:(NSRect)newBounds {
    BOOL changed=!NSEqualRects(self.bounds,newBounds);
    [super setBounds:newBounds];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setFrameRotation:(CGFloat)rotation {
    BOOL changed=self.frameRotation!=rotation;
    [super setFrameRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setFrameCenterRotation:(CGFloat)rotation {
    BOOL changed=self.frameCenterRotation!=rotation;
    [super setFrameCenterRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)setBoundsRotation:(CGFloat)rotation {
    BOOL changed=self.boundsRotation!=rotation;
    [super setBoundsRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
}

- (void)viewDidMoveToWindow {
    NSWindow *priorWindow=self.window;
    [super viewDidMoveToWindow];
    if(priorWindow!=self.window)
        CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
    // The view overrides mouseMoved: to drive hover enter/leave, but AppKit only
    // delivers mouseMoved while the window opts in. Without this, hover was
    // observable ONLY on the mouseDown path (which calls updateHoverAtPoint
    // directly), so UI-only consumers saw no HOVER_ENTER/LEAVE on a plain move.
    if (self.window) {
        self.window.acceptsMouseMovedEvents = YES;
    }
    [self updateDrawableSize];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    CjguiBumpCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
    [self updateDrawableSize];
}

- (void)updateDrawableSize {
    if (!self.metalLayer || self.invalidated) {
        return;
    }
    CAMetalLayer *layer = self.metalLayer;
    CGFloat scale = [self currentBackingScale];
    CGRect bounds = self.bounds;
    CGSize pointSize = bounds.size;
    BOOL replacement = self.drawableGeometryLayer != layer;
    if (replacement || !CGRectEqualToRect(self.drawableGeometryBounds, bounds))
        layer.frame = bounds;
    if (replacement || self.drawableGeometryScale != scale)
        layer.contentsScale = scale;
    // Request integral texels covering the full logical content. Child
    // layout and text coordinates remain subpoint-precise.
    CGSize size = CGSizeMake(ceil(pointSize.width * scale), ceil(pointSize.height * scale));
    if (replacement || !CGSizeEqualToSize(self.drawableGeometrySize, size))
        layer.drawableSize = size;
    self.drawableGeometryLayer = layer;
    self.drawableGeometryBounds = bounds;
    self.drawableGeometryScale = scale;
    self.drawableGeometrySize = size;
}

- (void)invalidateBridgeResources {
    if (self.invalidated) {
        return;
    }
    self.invalidated = YES;
    // An externally retained retired view must not own its accepted scene.
    self.composableNodes = @[];
    CjguiInvalidateCoordinateLifetimeForIdentity(self.sessionToken,self.coordinateSessionGeneration);
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,31);
    self.layer = nil;
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,32);
    self.metalLayer = nil;
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,33);
    self.commandQueue = nil;
    self.device = nil;
    self.composableImagePipeline = nil;
    self.composablePipeline = nil;
    self.composableVectorPipeline = nil;
    self.composableMultisampleImagePipeline = nil;
    self.composableMultisamplePipeline = nil;
    self.composableMultisampleVectorPipeline = nil;
    self.composableMultisampleTexture = nil;
    self.composableUsesMultisampling = NO;
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,34);
    [self.effectGroupCache removeAllObjects];
    [self.backdropCache removeAllObjects];
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,35);
    self.effectPipelines = nil;
    CjguiTraceDestroyCallee(self.sessionToken,self.coordinateSessionGeneration,36);
}

- (BOOL)encodeComposableNodes:(id<MTLRenderCommandEncoder>)encoder drawableSize:(CGSize)drawableSize {
    return CjguiEncodeComposableNodes(self, encoder, drawableSize);
}

@end
