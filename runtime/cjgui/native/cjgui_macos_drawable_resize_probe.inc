// Opt-in diagnostics for the full candidate's present boundary. All access
// to the probe state runs on AppKit's main thread.
static uint64_t gCjguiDrawableResizeProbeSession;
static BOOL gCjguiDrawableResizeAwaitingBegin;

static void CjguiProbeResizeBeforeDrawablePresent(CJGuiInternalSession *ctx,
                                                  CjguiPreparedFrameResourceProof *proof) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{ enabled = getenv("CJGUI_DRAWABLE_RESIZE_PROBE") != NULL; });
    if (!enabled || gCjguiDrawableResizeProbeSession || ctx.composableSceneVersion < 3 ||
        !ctx.window.isVisible || !CjguiStagedDrawableLeaseIsCurrent(ctx, proof)) return;
    gCjguiDrawableResizeProbeSession = ctx.rendererSessionToken;
    CjguiDrawableLease *lease = proof.drawableLease;
    NSSize oldContent = ctx.window.contentView.bounds.size;
    [ctx.window setContentSize:NSMakeSize(oldContent.width + 17.0, oldContent.height + 11.0)];
    CGSize actual = ctx.view.metalLayer.drawableSize;
    fprintf(stderr, "CJGUI_DRAWABLE_RESIZE FORCED session=%llu preparation=%llu lease=%llu "
            "old_px=%.0fx%.0f new_px=%.0fx%.0f resize_version=%llu\n",
            (unsigned long long)ctx.rendererSessionToken, (unsigned long long)proof.preparationId,
            (unsigned long long)lease.requestSequence, lease.drawableSize.width, lease.drawableSize.height,
            actual.width, actual.height, (unsigned long long)ctx.resizeVersion);
}

static void CjguiTraceDrawableResizeRefusal(CJGuiInternalSession *ctx,
                                            CjguiPreparedFrameResourceProof *proof) {
    const BOOL forced = gCjguiDrawableResizeProbeSession == ctx.rendererSessionToken;
    if (!forced && !getenv("CJGUI_DRAWABLE_RESIZE_TRACE")) return;
    if (forced) gCjguiDrawableResizeAwaitingBegin = YES;
    CjguiDrawableLease *lease = proof.drawableLease;
    CGSize actual = ctx.view.metalLayer.drawableSize;
    fprintf(stderr, "CJGUI_DRAWABLE_RESIZE NATIVE_REFUSAL prelude=present_preflight status=%u session=%llu "
            "preparation=%llu lease=%llu old_px=%.0fx%.0f new_px=%.0fx%.0f "
            "native_accepted=%llu candidate=%llu selection_transfer=%llu\n",
            CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE, (unsigned long long)ctx.rendererSessionToken,
            (unsigned long long)proof.preparationId, (unsigned long long)lease.requestSequence,
            lease.drawableSize.width, lease.drawableSize.height, actual.width, actual.height,
            (unsigned long long)ctx.composableSceneVersion, (unsigned long long)proof.sceneVersion,
            (unsigned long long)ctx.selectionTransferCapsule.transferId);
}

static void CjguiTraceDrawableResizeNextBegin(CJGuiInternalSession *ctx, uint64_t preparation,
                                              uint64_t base, uint64_t candidate) {
    if (!gCjguiDrawableResizeAwaitingBegin || gCjguiDrawableResizeProbeSession != ctx.rendererSessionToken) return;
    gCjguiDrawableResizeAwaitingBegin = NO;
    fprintf(stderr, "CJGUI_DRAWABLE_RESIZE NEXT_BEGIN session=%llu preparation=%llu base=%llu "
            "native_accepted=%llu candidate=%llu\n", (unsigned long long)ctx.rendererSessionToken,
            (unsigned long long)preparation, (unsigned long long)base,
            (unsigned long long)ctx.composableSceneVersion, (unsigned long long)candidate);
}
