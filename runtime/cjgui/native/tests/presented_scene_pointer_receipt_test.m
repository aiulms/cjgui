#if !__has_include("../cjgui_macos_presented_scene.h")
#include <stdio.h>
int main(void) {
    fprintf(stderr, "FAIL original pointer timestamp has no presented-frame receipt\n");
    return 1;
}
#else
#import "../cjgui_internal_renderer.m"

static int failures;
#define CHECK(condition, name) do { \
    BOOL passed = (condition); \
    printf("%s %s\n", passed ? "PASS" : "FAIL", (name)); \
    failures += !passed; \
} while (0)

static CjguiMacosPresentedScene Frame(uint64_t scene, uint64_t frame, uint64_t coordinate,
                                      uint64_t layer, uint64_t drawable, uint64_t time) {
    return (CjguiMacosPresentedScene){scene, frame, coordinate, layer, drawable, time};
}

static CJGuiInternalComposableSceneNode *TextNode(uint64_t id, uint32_t index, int64_t y) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    node.node = (CjguiInternalRendererComposableNode){
        .nodeId = id, .resourceId = 100 + id, .nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT,
        .projectionVersion = 10, .acceptedBindingEpoch = 3, .inputScope = 7,
        .x = 10, .y = y, .width = 80, .height = 16, .isInteractive = 1,
        .semanticState = CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_TARGET,
        .clipConstraintCount = 1, .clip0X = 10, .clip0Y = 0, .clip0Width = 100,
        .clip0Height = 200, .clip0CornerRadius = 5,
    };
    node.geometry = (CjguiInternalRendererComposableGeometry){.nodeId = id, .clipCount = 1, .translateX = 0.25};
    node.index = index;
    node.value = [NSString stringWithFormat:@"source_%llu", (unsigned long long)id];
    return node;
}

static void TestHistoricalTextHit(CJGuiInternalSession *ctx) {
    __weak CJGuiInternalComposableSceneNode *weakOldA;
    CjguiMacPresentedHitScene *oldHitScene;
    CJGuiInternalComposableSceneNode *currentA;
    CJGuiInternalComposableSceneNode *currentB;
    @autoreleasepool {
        CJGuiInternalComposableSceneNode *oldA = TextNode(61, 0, 20);
        CJGuiInternalComposableSceneNode *oldB = TextNode(62, 1, 50);
        weakOldA = oldA;
        oldHitScene = [[CjguiMacPresentedHitScene alloc] initWithNodes:@[oldA, oldB] textBindingEpoch:12];
        currentA = CjguiCloneComposableSceneNode(ctx, oldA, 0, 11);
        currentB = CjguiCloneComposableSceneNode(ctx, oldB, 1, 11);
    }
    CHECK(weakOldA == nil, "presentation_history_owns_no_live_node");
    CjguiInternalRendererComposableGeometry move = currentA.geometry;
    move.translateY = -30;
    currentA.geometry = move;
    move = currentB.geometry;
    move.translateY = -30;
    currentB.geometry = move;
    NSArray<CJGuiInternalComposableSceneNode *> *current = @[currentA, currentB];
    NSPoint point = NSMakePoint(13, 25);
    CHECK(CjguiMacSceneNodeAtPoint(current, point) == currentB,
        "different_accepted_text_is_now_under_the_original_point");
    currentA.value = [NSString stringWithFormat:@"source_%d", 61];
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, current, currentB, point, NULL) == currentA,
        "old_visible_text_maps_to_live_COW_node_with_same_body");
    CJGuiInternalComposableSceneNode *background = TextNode(63, 2, 0);
    CjguiInternalRendererComposableNode backgroundDeclaration = background.node;
    backgroundDeclaration.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA;
    backgroundDeclaration.semanticState = CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_BACKGROUND;
    backgroundDeclaration.height = 100;
    background.node = backgroundDeclaration;
    NSArray<CJGuiInternalComposableSceneNode *> *backgroundNodes = @[background, currentA];
    CHECK(CjguiMacSceneNodeAtPoint(backgroundNodes, point) == background &&
        CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, backgroundNodes, background, point, NULL) == currentA,
        "visible_text_keeps_capture_when_accepted_layout_has_text_background_at_point");
    backgroundDeclaration.inputScope++;
    background.node = backgroundDeclaration;
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, backgroundNodes, background, point, NULL) == background,
        "text_background_in_another_scope_keeps_its_original_hit");

    CJGuiInternalComposableSceneNode *oldViewport = TextNode(64, 0, 0);
    CjguiInternalRendererComposableNode oldViewportDeclaration = oldViewport.node;
    oldViewportDeclaration.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA;
    oldViewportDeclaration.semanticState = CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_VIEWPORT;
    oldViewportDeclaration.height = 100;
    oldViewport.node = oldViewportDeclaration;
    CJGuiInternalComposableSceneNode *oldText = TextNode(61, 1, 20);
    oldText.presentedContentIdentity = currentA.presentedContentIdentity;
    CjguiMacPresentedHitScene *oldViewportScene = [[CjguiMacPresentedHitScene alloc]
        initWithNodes:@[oldViewport, oldText] textBindingEpoch:12];
    CJGuiInternalComposableSceneNode *viewport = CjguiCloneComposableSceneNode(ctx, oldViewport, 0, 11);
    NSArray<CJGuiInternalComposableSceneNode *> *viewportNodes = @[viewport, currentA];
    CHECK(CjguiMacScenePrimaryDownNodeAtPoint(viewportNodes, point, YES, YES, 11) == viewport,
        "ordinary_scroll_focus_keeps_its_same_scene_route");
    CHECK(CjguiMacResolvePresentedTextHit(oldViewportScene, 10, 12, viewportNodes, viewport, point, NULL) == currentA,
        "visible_text_survives_accepted_scroller_without_pointer_capture_style");
    CjguiInternalRendererComposableNode viewportDeclaration = viewport.node;
    viewportDeclaration.semanticState = 0;
    viewport.node = viewportDeclaration;
    CHECK(CjguiMacResolvePresentedTextHit(oldViewportScene, 10, 12, viewportNodes, viewport, point, NULL) == viewport,
        "unrelated_scroll_area_cannot_become_a_text_pointer_region");
    viewportDeclaration.semanticState = CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_VIEWPORT;
    viewportDeclaration.nodeId++;
    viewport.node = viewportDeclaration;
    CHECK(CjguiMacResolvePresentedTextHit(oldViewportScene, 10, 12, viewportNodes, viewport, point, NULL) == viewport,
        "replacement_scroll_area_cannot_claim_an_old_text_hit");

    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 13, current, currentB, point, NULL) == nil,
        "text_owner_binding_change_refuses_unrelated_text");
    CjguiInternalRendererComposableNode declaration = currentA.node;
    declaration.acceptedBindingEpoch++;
    currentA.node = declaration;
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, current, currentB, point, NULL) == nil,
        "node_binding_change_refuses_unrelated_text");
    declaration.acceptedBindingEpoch--;
    currentA.node = declaration;
    currentA.value = @"changed source";
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, current, currentB, point, NULL) == nil,
        "text_content_replacement_refuses_unrelated_text");
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, @[currentB], currentB, point, NULL) == nil,
        "historical_text_removed_from_current_scene_refuses_unrelated_text");
    declaration = currentB.node;
    declaration.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON;
    currentB.node = declaration;
    CHECK(CjguiMacResolvePresentedTextHit(oldHitScene, 10, 12, current, currentB, point, NULL) == currentB,
        "normal_non_text_hit_keeps_responder_path");
}

static void TestFifo(CJGuiInternalSession *ctx, uint64_t session, CjguiMacPointerPresentationEvent original) {
    CJGuiInternalComposableSceneNode *node = TextNode(71, 0, 20);
    ctx.composableSceneVersion = 12;
    [ctx.composableNodes addObject:node];
    const uint64_t gesture = 71;
    const uint32_t begin = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN;
    const uint32_t move = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE;
    const uint32_t end = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END;
    NSPoint point = NSMakePoint(13.125, 25.5);
    original.eventKind = begin;
    original.eventNanoseconds = 114;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){original, point};
    CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx, begin, node, point, gesture),
        "original_begin_admitted_by_existing_FIFO");
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){0};
    CjguiInternalRendererEvent event = {0};
    uint64_t scene = 0, frame = 0, at = 0;
    CHECK(cjgui_internal_renderer_pump_event(session, 0, &event) == 0 && event.kind == begin &&
        event.projectionVersion == 12 &&
        cjgui_internal_renderer_owner_consumed_pointer_presentation(session, gesture, begin, &scene, &frame, &at) == 1 &&
        scene == 11 && frame == 21 && at == 114, "direct_pump_exposes_old_frame_without_rewriting_accepted_projection");

    original.eventKind = move;
    original.eventNanoseconds = 116;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){original, point};
    CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx, move, node, point, gesture),
        "first_real_move_admitted");
    original.eventNanoseconds = 122;
    NSPoint lastPoint = NSMakePoint(23.125, 29.25);
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){original, lastPoint};
    CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx, move, node, lastPoint, gesture) &&
        ctx.pendingInteractions.count == 1, "adjacent_real_moves_still_coalesce");
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){0};
    CjguiInternalRendererPointerEventGeometry geometry = {0};
    CHECK(cjgui_internal_renderer_pump_event(session, 0, &event) == 0 && event.kind == move &&
        cjgui_internal_renderer_pumped_pointer_geometry(session, &geometry) == CJGUI_INTERNAL_RENDERER_OK &&
        geometry.present == 1 && geometry.x == lastPoint.x && geometry.y == lastPoint.y &&
        cjgui_internal_renderer_owner_consumed_pointer_presentation(session, gesture, move, &scene, &frame, &at) == 1 &&
        scene == 12 && frame == 22 && at == 122, "coalesced_move_keeps_last_actual_time_and_exact_point");

    CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx, end, node, lastPoint, gesture) &&
        cjgui_internal_renderer_pump_event(session, 0, &event) == 0 && event.kind == end &&
        cjgui_internal_renderer_owner_consumed_pointer_presentation(session, gesture, end, &scene, &frame, &at) == 0,
        "synthetic_terminal_stays_legacy_and_clears_previous_receipt");
}

static void TestAsyncFifo(CJGuiInternalSession *ctx, uint64_t session, CjguiMacPointerPresentationEvent original) {
    const uint32_t begin = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN;
    const uint64_t gesture = 72;
    NSPoint point = NSMakePoint(13.5, 25.25);
    original.eventKind = begin;
    original.eventNanoseconds = 112;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){original, point};
    BOOL queued = CjguiEnqueueComposableCapturedPointerInteraction(ctx, begin,
        ctx.composableNodes.firstObject, point, gesture);
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){0};
    CHECK(queued, "async_owner_physical_begin_admitted");
    if (!queued) return;

    BOOL dispatcherWasEnabled = gCjguiMainThreadDispatchEnabled;
    gCjguiMainThreadDispatchEnabled = YES;
    dispatch_queue_t owner = dispatch_queue_create("cjgui.test.pointer.presentation", DISPATCH_QUEUE_SERIAL);
    dispatch_semaphore_t returned = dispatch_semaphore_create(0);
    __block CjguiInternalRendererEvent pending = {0};
    dispatch_async(owner, ^{
        (void)cjgui_internal_renderer_pump_event(session, 0, &pending);
        dispatch_semaphore_signal(returned);
    });
    BOOL firstReturned = dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
    CHECK(firstReturned && pending.kind == CJGUI_INTERNAL_RENDERER_EVENT_NONE,
        "first_owner_poll_returns_before_main_dequeues");

    BOOL ready = NO;
    uint64_t until = CjguiCaretBlinkClockMicros() + 1000000;
    while (firstReturned && !ready && CjguiCaretBlinkClockMicros() < until) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.001, true);
        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        ready = gCjguiOwnerPumpTickets[session - 1].state == CjguiOwnerPumpTicketReady;
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    }
    CHECK(ready, "main_completed_existing_async_ticket");
    if (ready) {
        __block BOOL received = NO;
        dispatch_async(owner, ^{
            CjguiInternalRendererEvent event = {0};
            uint64_t scene = 0, frame = 0, at = 0;
            received = cjgui_internal_renderer_pump_event(session, 0, &event) == CJGUI_INTERNAL_RENDERER_OK &&
                event.kind == begin && event.bindingEpoch == gesture &&
                cjgui_internal_renderer_owner_consumed_pointer_presentation(session, gesture, begin, &scene, &frame, &at) == 1 &&
                scene == 11 && frame == 21 && at == 112;
            dispatch_semaphore_signal(returned);
        });
        BOOL done = dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
        CHECK(done && received, "ready_ticket_delivers_same_original_time_to_owner_thread");
    }
    gCjguiMainThreadDispatchEnabled = dispatcherWasEnabled;
}

@interface D791KeyWindowSurface : NSObject
@end
@implementation D791KeyWindowSurface
- (BOOL)isKeyWindow { return YES; }
@end

@interface D791LatePointerOverlay : CJGuiInternalComposableSceneOverlay
@property(nonatomic, strong) D791KeyWindowSurface *keySurface;
@end
@implementation D791LatePointerOverlay
- (NSWindow *)window { return (NSWindow *)self.keySurface; }
- (void)updateHoverAtPoint:(NSPoint)point { (void)point; }
@end

static BOOL HoldReadyDownTicket(uint64_t session, dispatch_queue_t owner) {
    dispatch_semaphore_t returned = dispatch_semaphore_create(0);
    __block CjguiInternalRendererEvent pending = {0};
    dispatch_async(owner, ^{
        (void)cjgui_internal_renderer_pump_event(session, 0, &pending);
        dispatch_semaphore_signal(returned);
    });
    if (dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) ||
        pending.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE) return NO;
    uint64_t until = CjguiCaretBlinkClockMicros() + 1000000;
    while (CjguiCaretBlinkClockMicros() < until) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.001, true);
        pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
        BOOL ready = gCjguiOwnerPumpTickets[session - 1].state == CjguiOwnerPumpTicketReady;
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        if (ready) return YES;
    }
    return NO;
}

static void TestResolvedDownReceipt(BOOL sameScene, BOOL initiallyCovered, BOOL asyncTicket) {
    CJGuiInternalSession *ctx = [CJGuiInternalSession new];
    uint64_t session = CjguiAllocateSession(ctx);
    uint64_t generation = 0;
    uint64_t coordinate = cjgui_internal_renderer_coordinate_lifetime(session, &generation);
    const uint64_t layer = 9, eventNs = 114;
    const uint32_t begin = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN;
    const NSPoint point = NSMakePoint(13.125, 25.5);
    if (!session || !generation || !coordinate) { CHECK(NO, "down_receipt_fixture_lifetime"); return; }
    CjguiMacosPresentedSceneHistory *history = CjguiMacBeginPresentedSceneHistory(session, generation, coordinate, layer);
    CJGuiInternalComposableSceneNode *oldA = TextNode(81, 0, 20), *oldB = TextNode(82, 1, 50);
    CJGuiInternalComposableSceneNode *currentA = CjguiCloneComposableSceneNode(ctx, oldA, 0, 12);
    CJGuiInternalComposableSceneNode *currentB = CjguiCloneComposableSceneNode(ctx, oldB, 1, 12);
    CjguiInternalRendererComposableGeometry geometry = currentA.geometry;
    geometry.translateY = -30;
    currentA.geometry = geometry;
    geometry = currentB.geometry;
    geometry.translateY = -30;
    currentB.geometry = geometry;
    CjguiMacPresentedHitScene *oldHits = [[CjguiMacPresentedHitScene alloc]
        initWithNodes:@[oldA, oldB] textBindingEpoch:12];
    CjguiMacPresentedHitScene *newHits = [[CjguiMacPresentedHitScene alloc]
        initWithNodes:@[currentA, currentB] textBindingEpoch:12];
    BOOL seeded = !initiallyCovered || [history record:Frame(10, 20, coordinate, layer, 70, 100) hitScene:oldHits];
    CHECK(seeded && [history record:Frame(12, 23, coordinate, layer, 73, 120) hitScene:newHits],
        "down_receipt_bracket_seeded");

    ctx.composableSceneVersion = 12;
    ctx.ownedTextSessionEnabled = YES;
    ctx.ownedTextSessionBindingEpoch = 12;
    [ctx.composableNodes addObjectsFromArray:@[currentA, currentB]];
    D791LatePointerOverlay *overlay = [[D791LatePointerOverlay alloc] initWithFrame:NSZeroRect session:ctx];
    overlay.keySurface = [D791KeyWindowSurface new];
    overlay.nodes = [ctx.composableNodes copy];
    ctx.composableSceneOverlay = overlay;
    CjguiMacPointerPresentationEvent input = {
        .generation=generation, .coordinate=coordinate, .layer=layer, .eventNanoseconds=eventNs, .eventKind=begin,
    };
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){input, point};
    [overlay mouseDownAtPoint:point];
    overlay.keySurface = nil;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){0};
    uint64_t expectedNode = initiallyCovered ? oldA.node.nodeId : currentB.node.nodeId;
    CJGuiInternalQueuedInteraction *queued = ctx.pendingInteractions.lastObject;
    CHECK(queued.kind == begin && queued.nodeId == expectedNode && queued.hasPrecisePointer &&
        queued.precisePointerX == point.x && queued.precisePointerY == point.y,
        initiallyCovered ? "historical_hit_is_frozen_before_late_callback" :
        "uncovered_down_uses_the_actual_accepted_hit");

    BOOL dispatchWasEnabled = gCjguiMainThreadDispatchEnabled;
    dispatch_queue_t owner = nil;
    if (asyncTicket) {
        gCjguiMainThreadDispatchEnabled = YES;
        owner = dispatch_queue_create("cjgui.test.pointer.down.basis", DISPATCH_QUEUE_SERIAL);
        CHECK(HoldReadyDownTicket(session, owner), "main_dequeues_resolved_down_before_late_callback");
    }
    __block BOOL recorded = NO;
    dispatch_semaphore_t callback = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        recorded = [history record:Frame(sameScene ? 10 : 11, 21, coordinate, layer, 71, 111)
            hitScene:sameScene ? oldHits : newHits];
        dispatch_semaphore_signal(callback);
    });
    CHECK(!dispatch_semaphore_wait(callback, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) && recorded,
        "earlier_presentation_callback_enters_between_hit_and_owner_read");

    __block BOOL delivered = NO;
    __block uint64_t scene = 99, frame = 99, at = 99;
    __block uint32_t status = 0;
    void (^consume)(void) = ^{
        CjguiInternalRendererEvent event = {0};
        delivered = cjgui_internal_renderer_pump_event(session, 0, &event) == 0 &&
            event.kind == begin && event.nodeId == expectedNode && event.projectionVersion == 12;
        status = cjgui_internal_renderer_owner_consumed_pointer_presentation(session,
            event.bindingEpoch, begin, &scene, &frame, &at);
    };
    if (owner) {
        dispatch_semaphore_t consumed = dispatch_semaphore_create(0);
        dispatch_async(owner, ^{ consume(); dispatch_semaphore_signal(consumed); });
        CHECK(!dispatch_semaphore_wait(consumed, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)),
            "async_owner_reads_the_original_down_ticket");
    } else { consume(); }
    gCjguiMainThreadDispatchEnabled = dispatchWasEnabled;
    CHECK(delivered, "real_FIFO_delivers_same_selected_node_and_accepted_version");
    CHECK(at == eventNs, "owner_receipt_keeps_original_event_clock");
    if (sameScene) {
        CHECK(status == 1 && scene == 10 && frame == 21, "later_callback_same_scene_recovers_exact_frame");
    } else {
        CHECK(status == 2 && !scene && !frame, initiallyCovered ?
              "late_different_scene_cannot_reinterpret_an_already_resolved_text_down" :
              "late_different_scene_cannot_reinterpret_an_uncovered_accepted_down");
    }
    CjguiMacRetirePresentedSceneHistory(session, generation);
    CjguiReleaseSession(session);
}


int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        TestResolvedDownReceipt(NO, YES, NO);
        TestResolvedDownReceipt(YES, YES, NO);
        TestResolvedDownReceipt(NO, NO, NO);
        TestResolvedDownReceipt(NO, YES, YES);

        CJGuiInternalSession *ctx = [CJGuiInternalSession new];
        const uint64_t session = CjguiAllocateSession(ctx);
        uint64_t generation = 0;
        const uint64_t coordinate = cjgui_internal_renderer_coordinate_lifetime(session, &generation);
        if (!session || !generation || !coordinate) return 2;
        const uint64_t layer = 7;
        const uint32_t begin = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN;
        CjguiMacosPresentedSceneHistory *history = CjguiMacBeginPresentedSceneHistory(session, generation, coordinate, layer);
        CHECK(history != nil, "live_lifetime_binds_layer");
        uint64_t scene = 99, frame = 99, at = 99;
        CHECK(!cjgui_internal_renderer_current_presented_scene(session, &scene, &frame, &at) &&
            scene == 0 && frame == 0 && at == 0, "submission_is_not_presentation");
        CHECK([history record:Frame(10, 20, coordinate, layer, 70, 100) hitScene:nil],
            "first_actual_presentation");
        CHECK([history record:Frame(12, 22, coordinate, layer, 72, 120) hitScene:nil],
            "later_callback_arrives_first");

        CjguiMacPointerPresentationEvent original = {
            .generation = generation, .coordinate = coordinate, .layer = layer,
            .eventNanoseconds = 114, .eventKind = begin,
        };
        CjguiMacPublishOwnerConsumedPointerPresentation(session, 45, original);
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 45, begin, &scene, &frame, &at) == 1 &&
            scene == 10 && frame == 20 && at == 114, "original_time_excludes_newer_presented_frame");
        CHECK([history record:Frame(11, 21, coordinate, layer, 71, 111) hitScene:nil],
            "late_callback_records_true_time");
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 45, begin, &scene, &frame, &at) == 1 &&
            scene == 11 && frame == 21 && at == 114, "read_after_owner_consumption_uses_late_callback");
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 46, begin, &scene, &frame, &at) == 0 &&
            scene == 0 && frame == 0 && at == 0, "wrong_gesture_cannot_borrow_receipt");
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 45, begin + 1, &scene, &frame, &at) == 0 &&
            scene == 0 && frame == 0 && at == 0, "wrong_phase_cannot_borrow_receipt");
        __block uint32_t other = UINT32_MAX;
        dispatch_semaphore_t queried = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            uint64_t otherScene, otherFrame, otherAt;
            other = cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 45, begin,
                &otherScene, &otherFrame, &otherAt);
            dispatch_semaphore_signal(queried);
        });
        if (dispatch_semaphore_wait(queried, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) return 2;
        CHECK(other == 0, "wrong_native_thread_cannot_borrow_receipt");

        original.eventNanoseconds = 99;
        CjguiMacPublishOwnerConsumedPointerPresentation(session, 46, original);
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 46, begin, &scene, &frame, &at) == 2 &&
            scene == 0 && frame == 0 && at == 99, "real_event_without_coverage_is_not_legacy");
        CjguiMacPublishOwnerConsumedPointerPresentation(session, 0, (CjguiMacPointerPresentationEvent){0});
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 46, begin, &scene, &frame, &at) == 0 &&
            scene == 0 && frame == 0 && at == 0, "next_pump_without_pointer_clears_receipt");

        TestHistoricalTextHit(ctx);
        TestFifo(ctx, session, original);
        TestAsyncFifo(ctx, session, original);

        // First-frame interaction-paint custody is a scalar presentation fact:
        // it neither advances a frame/ticket nor fabricates a presented time.
        uint64_t custodyRequest = 0;
        uint32_t custodyTerminal = 0;
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 0 && custodyTerminal == 0,
            "fresh_session_has_no_first_frame_custody");
        ctx.firstFramePresentationRequest = 77;
        ctx.firstFramePresentationTerminal = 0;
        CjguiRecordPresentedDrawableTerminal(session, generation + 1, 77, 1);
        CjguiRecordPresentedDrawableTerminal(session, generation, 76, 1);
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 77 && custodyTerminal == 0,
            "wrong_generation_and_stale_request_leave_current_frame_waiting");
        CjguiRecordPresentedDrawableTerminal(session, generation, 77, 2);
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 77 && custodyTerminal == 2,
            "matching_skipped_presented_terminal_is_observable");
        CjguiRecordPresentedDrawableTerminal(session, generation, 77, 1);
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 77 && custodyTerminal == 2,
            "first_terminal_wins_without_fabricating_presented_time");
        CjguiRecordPresentedDrawableTerminal(session, generation, 78, 1);
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 77 && custodyTerminal == 2,
            "stale_lease_terminal_cannot_release_newer_custody");
        ctx.firstFramePresentationRequest = 0;
        ctx.firstFramePresentationTerminal = 0;
        CjguiRecordPresentedDrawableTerminal(session, generation, 79, 1);
        CHECK(cjgui_internal_renderer_first_frame_presentation(session, &custodyRequest, &custodyTerminal) ==
                CJGUI_INTERNAL_RENDERER_OK && custodyRequest == 0 && custodyTerminal == 0,
            "terminal_without_consumed_lease_never_arms_custody");

        original.eventNanoseconds = 114;
        uint64_t newCoordinate = 0;
        CHECK(CjguiAdvanceCoordinateLifetimeEpoch(session, generation, &newCoordinate) && newCoordinate != coordinate,
            "coordinate_lifetime_advanced");
        CjguiMacPublishOwnerConsumedPointerPresentation(session, 47, original);
        CHECK(cjgui_internal_renderer_owner_consumed_pointer_presentation(session, 47, begin, &scene, &frame, &at) == 2 &&
            scene == 0 && frame == 0 && at == 114, "prior_coordinate_cannot_resume");
        CjguiMacosPresentedSceneHistory *next =
            CjguiMacBeginPresentedSceneHistory(session, generation, newCoordinate, 8);
        CHECK(next != history && ![history record:Frame(13, 23, coordinate, layer, 73, 130) hitScene:nil],
            "superseded_layer_callback_cannot_revive_history");
        CHECK(!cjgui_internal_renderer_current_presented_scene(session, &scene, &frame, &at),
            "new_layer_needs_actual_presentation");
        CHECK([next record:Frame(13, 24, newCoordinate, 8, 74, 131) hitScene:nil] &&
            cjgui_internal_renderer_current_presented_scene(session, &scene, &frame, &at) &&
            scene == 13 && frame == 24 && at == 131,
            "current_scene_reports_confirmed_drawable_only");
        BOOL retainedAllNew = YES;
        for (uint64_t i = 0; i < 32; ++i)
            retainedAllNew &= [next record:Frame(100 + i, 100 + i, newCoordinate, 8, 100 + i, 200 + i)
                hitScene:nil];
        CHECK(retainedAllNew && ![next record:Frame(14, 25, newCoordinate, 8, 75, 132) hitScene:nil],
            "older_callback_beyond_bounded_bracket_is_ignored");
        CjguiMacRetirePresentedSceneHistory(session, generation);
        CHECK(![next record:Frame(14, 25, newCoordinate, 8, 75, 132) hitScene:nil] &&
            !cjgui_internal_renderer_current_presented_scene(session, &scene, &frame, &at), "late_callback_after_retirement");
        return failures ? 1 : 0;
    }
}
#endif
