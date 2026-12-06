#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

// Only the drawable's Metal properties are simulated. No AppKit window or
// drawable pool is created. The callback, timer, release and joins are live.
@interface Wave14Drawable : NSObject
@property(nonatomic, strong) CAMetalLayer *layer;
@property(nonatomic) NSUInteger drawableID;
@property(atomic) CFTimeInterval presentedTime;
@end
@implementation Wave14Drawable
@end

static int failures;
#define CHECK(condition, label) do { \
    BOOL passed = (condition); \
    printf("%s %s\n", passed ? "PASS" : "FAIL", label); \
    failures += !passed; \
} while (0)

static CjguiPresentationSubmission Submission(CJGuiInternalSession *ctx,
    CAMetalLayer *layer, uint64_t frame, uint64_t request, uint32_t poolSize) {
    return (CjguiPresentationSubmission){
        .cadence = {
            .session = ctx.rendererSessionToken, .generation = ctx.sessionGeneration,
            .scene = frame + 100, .frame = frame, .windowNumber = 71,
            .drawableRequest = request, .submittedDrawableAvailable = 1, .submittedDrawableID = 3,
            .drawableLayer = (uint64_t)(uintptr_t)(__bridge void *)layer, .maximumDrawables = poolSize,
        },
        .commandBuffer = 0x1000 + frame, .surfaceID = (uint32_t)(40 + frame),
    };
}

static CjguiMacosPresentedScene Expected(CjguiPresentationSubmission submission) {
    CjguiFrameCadenceRecord r = submission.cadence;
    return (CjguiMacosPresentedScene){
        .scene = r.scene, .frame = r.frame,
        .coordinate = cjgui_internal_renderer_coordinate_lifetime(r.session, NULL),
        .layer = r.drawableLayer, .drawable = r.submittedDrawableID,
    };
}

static CjguiPresentationTraceRow Latest(const char *stage, uint64_t frame) {
    CjguiPresentationTraceRow result = {0};
    pthread_mutex_lock(&gCjguiPresentationTraceLock);
    for (size_t i = gCjguiPresentationTraceCount; i > 0; --i) {
        CjguiPresentationTraceRow row = gCjguiPresentationTrace[i - 1];
        if (row.submission.cadence.frame == frame && strcmp(row.stage, stage) == 0) {
            result = row;
            break;
        }
    }
    pthread_mutex_unlock(&gCjguiPresentationTraceLock);
    return result;
}

static Wave14Drawable *Drawable(CAMetalLayer *layer, CFTimeInterval seconds) {
    Wave14Drawable *drawable = [Wave14Drawable new];
    drawable.layer = layer;
    drawable.drawableID = 3;
    drawable.presentedTime = seconds;
    return drawable;
}

static void Observe(CjguiPresentationSubmission submission, CjguiPresentationReadback *readback,
    Wave14Drawable *submitted, Wave14Drawable *callback) {
    CjguiObserveDrawablePresentation(submission, Expected(submission), nil, nil, 0,
        (id<MTLDrawable>)submitted, (id<MTLDrawable>)callback, readback, YES);
}

static BOOL WaitForRelease(const char *stage, uint64_t frame) {
    uint64_t deadline = CjguiOwnerTraceNanoseconds() + 500 * NSEC_PER_MSEC;
    // Deliberately don't pump the main queue. A stopped or hidden window
    // doesn't get to extend a readback past the background timer.
    while (!Latest(stage, frame).stage && CjguiOwnerTraceNanoseconds() < deadline)
        usleep(500);
    return Latest(stage, frame).stage && atomic_load(&gCjguiPresentationPoolHolds) == 0;
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 2 || setenv("CJGUI_FRAME_CADENCE_TRACE_PATH", argv[1], 1) ||
        !CjguiFrameCadenceEnabled()) return 2;
    CJGuiInternalSession *ctx = [CJGuiInternalSession new];
    NSObject *closeSource = [NSObject new];
    ctx.window = (NSWindow *)closeSource;
    if (!CjguiAllocateSession(ctx)) return 2;
    ctx.publishingCommandSourceItems = @[];
    ctx.composableSceneOverlay = [CJGuiInternalComposableSceneOverlay new];
    ctx.composableSceneOverlay.acceptedPaintAcquisitionMode = YES;
    CHECK(cjgui_internal_renderer_present_clear(ctx.rendererSessionToken, NULL, NULL) ==
        CJGUI_INTERNAL_RENDERER_SCENE_STALE, "nested_accepted_repaint_cannot_encode_staged_scene");
    CHECK(CjguiPresentComposableSceneOnMain(ctx.rendererSessionToken, NULL) ==
        CJGUI_INTERNAL_RENDERER_SCENE_STALE, "nested_projection_does_not_replace_active_publication");
    ctx.composableSceneOverlay = nil;
    ctx.publishingCommandSourceItems = nil;
    CAMetalLayer *layer = [CAMetalLayer layer];
    CjguiPresentationSubmission first = Submission(ctx, layer, 1, 41, 3);
    CjguiPresentationReadback *firstReadback =
        CjguiBeginPresentationReadback(ctx, first, Expected(first), nil, nil);
    __weak Wave14Drawable *weakDrawable;
    @autoreleasepool {
        Wave14Drawable *drawable = Drawable(layer, 0.0);
        weakDrawable = drawable;
        Observe(first, firstReadback, drawable, drawable);
    }
    CjguiPresentationTraceRow raw = Latest("callback", 1);
    CHECK(raw.stage && raw.rawAvailable && raw.rawTime == 0.0 && !raw.readbackAvailable,
        "raw_callback_zero_preserved");
    CHECK(weakDrawable != nil && atomic_load(&gCjguiPresentationPoolHolds) == 1,
        "same_drawable_survives_callback_scope");
    @autoreleasepool { weakDrawable.presentedTime = 123.125; }
    CHECK(WaitForRelease("readback_confirmed", 1) && weakDrawable == nil, "same_drawable_released_on_positive_readback");
    CjguiPresentationTraceRow readback = Latest("readback_confirmed", 1);
    CHECK(readback.stage && readback.rawAvailable && readback.rawTime == 0.0 &&
        readback.readbackAvailable && readback.readbackTime == 123.125 &&
        readback.submission.cadence.drawableRequest == 41 &&
        readback.submission.commandBuffer == first.commandBuffer &&
        readback.submission.surfaceID == first.surfaceID && readback.poolHeld == 0,
        "positive_readback_is_separate_and_has_same_join");

    CjguiPresentationSubmission timeout = Submission(ctx, layer, 2, 42, 3);
    CjguiPresentationReadback *timeoutReadback =
        CjguiBeginPresentationReadback(ctx, timeout, Expected(timeout), nil, nil);
    @autoreleasepool {
        Wave14Drawable *drawable = Drawable(layer, 0.0);
        weakDrawable = drawable;
        Observe(timeout, timeoutReadback, drawable, drawable);
    }
    CHECK(WaitForRelease("readback_timeout", 2) && weakDrawable == nil, "timeout_releases_live_drawable_without_main_queue");
    readback = Latest("readback_timeout", 2);
    CHECK(readback.stage && readback.rawTime == 0.0 && readback.readbackAvailable &&
        readback.readbackTime == 0.0 && readback.poolHeld == 0 &&
        !Latest("readback_confirmed", 2).stage,
        "timeout_records_zero_readback_as_unconfirmed");

    CjguiPresentationSubmission old = Submission(ctx, layer, 3, 43, 3);
    CjguiPresentationReadback *oldReadback =
        CjguiBeginPresentationReadback(ctx, old, Expected(old), nil, nil);
    @autoreleasepool {
        Wave14Drawable *drawable = Drawable(layer, 0.0);
        weakDrawable = drawable;
        Observe(old, oldReadback, drawable, drawable);
    }
    CjguiRecordDrawableTransition(ctx, "acquire_request", nil, YES);
    CHECK(weakDrawable == nil && atomic_load(&gCjguiPresentationPoolHolds) == 0 &&
        Latest("readback_superseded", 3).stage, "new_acquisition_releases_old_pool_hold_synchronously");
    CjguiPresentationSubmission next = Submission(ctx, layer, 4, 44, 3);
    CjguiPresentationReadback *nextReadback =
        CjguiBeginPresentationReadback(ctx, next, Expected(next), nil, nil);
    @autoreleasepool {
        Wave14Drawable *current = Drawable(layer, 0.0);
        Wave14Drawable *stale = Drawable(layer, 0.0);
        Observe(next, nextReadback, current, stale);
        CHECK(atomic_load(&gCjguiPresentationPoolHolds) == 0 &&
            Latest("callback_mismatch", 4).stage, "matching_layer_and_id_cannot_join_different_object");
        Observe(next, nextReadback, current, current);
        Observe(old, oldReadback, stale, stale);
        weakDrawable = current;
    }
    CHECK(atomic_load(&gCjguiPresentationPoolHolds) == 1 &&
        Latest("callback", 3).submission.cadence.drawableRequest == 43 &&
        Latest("callback", 4).submission.cadence.drawableRequest == 44,
        "late_old_callback_keeps_its_own_join_and_cannot_reacquire");
    ctx.destroyed = YES;
    CjguiCancelDrawableSlot(ctx);
    CHECK(weakDrawable == nil && atomic_load(&gCjguiPresentationPoolHolds) == 0 &&
        Latest("readback_retired", 4).stage, "session_retirement_releases_hold_synchronously");

    ctx.destroyed = NO;
    CjguiPresentationSubmission closing = Submission(ctx, layer, 5, 45, 3);
    CjguiPresentationReadback *closingReadback =
        CjguiBeginPresentationReadback(ctx, closing, Expected(closing), nil, nil);
    @autoreleasepool {
        Wave14Drawable *drawable = Drawable(layer, 0.0);
        weakDrawable = drawable;
        Observe(closing, closingReadback, drawable, drawable);
    }
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowWillCloseNotification object:closeSource];
    CHECK(weakDrawable == nil && atomic_load(&gCjguiPresentationPoolHolds) == 0 &&
        Latest("readback_closed", 5).stage, "window_close_notification_releases_hold_synchronously");

    CjguiPresentationSubmission two = Submission(ctx, layer, 6, 46, 2);
    CHECK(!CjguiBeginPresentationReadback(ctx, two, Expected(two), nil, nil),
        "two_drawable_pool_does_not_admit_a_diagnostic_hold");
    CjguiPresentationSubmission pending = Submission(ctx, layer, 7, 47, 3);
    CjguiPresentationReadback *pendingReadback =
        CjguiBeginPresentationReadback(ctx, pending, Expected(pending), nil, nil);
    @autoreleasepool {
        Wave14Drawable *drawable = Drawable(layer, 0.0);
        weakDrawable = drawable;
        Observe(pending, pendingReadback, drawable, drawable);
    }
    CjguiInvalidateCoordinateLifetimeForIdentity(ctx.rendererSessionToken, ctx.sessionGeneration);
    CHECK(WaitForRelease("readback_retired", 7) && weakDrawable == nil &&
        !Latest("readback_confirmed", 7).stage, "invalidated_coordinate_cannot_publish_a_later_readback");
    ctx.window = nil;
    CjguiReleaseSession(ctx.rendererSessionToken);
    return failures != 0;
} }
