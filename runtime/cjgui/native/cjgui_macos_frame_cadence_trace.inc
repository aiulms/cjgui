// Read-only window, view, layer and drawable facts for the cadence recorder.

enum {
    CjguiCadenceAppActive=1u, CjguiCadenceWindowKey=2u, CjguiCadenceWindowMain=4u,
    CjguiCadenceWindowVisible=8u, CjguiCadenceWindowMiniaturized=16u,
    CjguiCadenceWindowOnActiveSpace=32u, CjguiCadenceWindowHasScreen=64u,
    CjguiCadenceViewWindowMatches=128u, CjguiCadenceViewHasSuperview=256u,
    CjguiCadenceViewHidden=512u, CjguiCadenceViewLayerMatches=1024u,
    CjguiCadenceLayerHasSuperlayer=2048u, CjguiCadenceLayerHidden=4096u
};
static CjguiFrameCadenceRecord CjguiFrameCadenceSnapshot(CJGuiInternalSession *ctx,uint64_t frame) {
    CjguiFrameCadenceRecord r={0};
    if(!ctx) return r;
    r.session=ctx.rendererSessionToken; r.generation=ctx.sessionGeneration;
    r.drawableRequest=ctx.view.lastDrawableAcquireRequest;
    r.drawableLayer=(uint64_t)(uintptr_t)(__bridge void *)ctx.view.metalLayer;
    r.drawableWidth=(uint32_t)MAX(0.0,ctx.view.metalLayer.drawableSize.width);
    r.drawableHeight=(uint32_t)MAX(0.0,ctx.view.metalLayer.drawableSize.height);
    r.drawableFormat=(uint32_t)ctx.view.metalLayer.pixelFormat;
    CjguiFrameCadenceApplyCurrentChoice(&r);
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
