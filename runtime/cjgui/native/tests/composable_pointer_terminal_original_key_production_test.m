// The real pointer producer has ended capture, while its common final choice
// has not installed yet. The original Window key must not edit BEGIN's caret.
#define CJGUI_ORIGINAL_KEY_CUSTODY_NO_MAIN 1
#import "composable_command_original_key_custody_production_test.m"

// The normal fixture keeps its foreground mode. The optional test mode
// supplies only the AppKit key-window identity for an unshown local window.
static BOOL pointerFixtureOffscreen;
static __weak NSWindow *pointerFixtureKeyWindow;
static IMP pointerFixtureOriginalKeyWindow;

@interface PointerFixtureOffscreenWindow : CommandCustodyWindow
@end
@implementation PointerFixtureOffscreenWindow
- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style
    backing:(NSBackingStoreType)backing defer:(BOOL)defer {
    (void)defer;
    return [super initWithContentRect:rect styleMask:style backing:backing defer:NO];
}
- (BOOL)isKeyWindow { return self == pointerFixtureKeyWindow || [super isKeyWindow]; }
@end

static NSWindow *PointerFixtureKeyWindow(id app, SEL selector) {
    return pointerFixtureKeyWindow ?: ((NSWindow *(*)(id, SEL))pointerFixtureOriginalKeyWindow)(app, selector);
}

static CJGuiInternalSession *PointerTerminalFixture(id<MTLDevice> device,
    CjguiInternalSelectionTransferReceipt *receipt) {
    if (!pointerFixtureOffscreen) return OriginalCommandFixture(device, receipt);
    ProductionFixtureWindowClass = PointerFixtureOffscreenWindow.class;
    CJGuiInternalSession *ctx = ButtonFixture(device, YES, receipt);
    ProductionFixtureWindowClass = Nil;
    if (ctx) {
        ((CJGuiInternalWindow *)ctx.window).cjguiSession = ctx;
        pointerFixtureKeyWindow = ctx.window;
        CHECK(!ctx.window.visible && NSApp.keyWindow == ctx.window,
            "pointer_terminal_fixture_uses_its_unshown_offscreen_window");
    }
    return ctx;
}

#ifdef CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY
static int FreezeActualPointerStatus(CJGuiInternalSession *ctx, int64_t revision, int64_t anchor,
    int64_t focus, uint64_t *identity) {
    CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,
        .gesture=q.pointerStreamBindingEpoch,.first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,
        .previous=q.pointerStreamPreviousSequence,.coordinate=q.coordinateEpoch,.scene=q.projectionVersion,
        .nodeId=q.nodeId,.resourceId=q.resourceId,.nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
    int status=cjgui_internal_renderer_freeze_pointer_selection_dispatch(ctx.rendererSessionToken,
        &origin,10,revision,anchor,focus,identity);
    fprintf(stderr,"pointer_actual_dispatch_frozen phase=%u sequence=%llu:%llu status=%d identity=%llu\n",
        origin.phase,(unsigned long long)origin.first,(unsigned long long)origin.last,status,(unsigned long long)*identity);
    return status;
}
static uint64_t FreezeActualPointer(CJGuiInternalSession *ctx,int64_t revision,int64_t anchor,int64_t focus) {
    uint64_t identity=0;
    int status=FreezeActualPointerStatus(ctx,revision,anchor,focus,&identity);
    CHECK(status==0 && identity,"pointer_raw_dispatch_frozen_from_actual_dequeued_FIFO_not_local_sequence");
    return identity;
}
static CjguiInternalSelectionTransferReceipt lastActualPointerReceipt;
static BOOL InstallActualPointerB(CJGuiInternalSession *ctx,uint64_t identity,uint32_t anchor,uint32_t focus,
    int64_t revision,uint8_t coversEnd) {
    uint64_t token=ctx.rendererSessionToken,transfer=0;
    int created=cjgui_internal_renderer_selection_transfer_create(token,&transfer);
    NSData *body=[ctx.composableSceneOverlay.nodes[1].value dataUsingEncoding:NSUTF8StringEncoding];
    CjguiInternalSelectionTransferCandidate c=CaptureCandidateForTarget(ctx,transfer,
        ctx.composableSceneVersion,0,body);
    c.targetAnchor16=anchor;c.targetFocus16=focus;uint8_t bytes[65536]={0};
    int captured=created==0 ? cjgui_internal_renderer_selection_transfer_capture_current(token,&c,bytes,sizeof(bytes)) : -1;
    int bound=captured==0 ? cjgui_internal_renderer_bind_pointer_selection_dispatch(token,identity,transfer) : -1;
    int published=bound==0 ? cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer) : -1;
    CjguiInternalSelectionTransferReceipt r={0};uint8_t retired=0;
    if(published==0) {
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
            if(q.originalCommandKey && !q.originalCommandKey.completedB)
                CHECK(CjguiOriginalKeyWaitsForB(ctx,q,ctx.selectionTransferCapsule),
                    "pointer_actual_predecessor_and_raw_share_the_same_Present_Finalizing_proof");
    }
    int installed=published==0 ? cjgui_internal_renderer_selection_transfer_install_b_retiring(token,transfer,&r,&retired) : -1;
    if(installed==0)lastActualPointerReceipt=r;
    int completed=installed==0 ? cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity,
        ctx.sessionGeneration,c.sourceWindowInstanceToken,c.sourceContextEpoch,&r,10,revision,anchor,focus,coversEnd) : -1;
    fprintf(stderr,"pointer_actual_B_first_status create=%d capture=%d bind=%d publish=%d install=%d completion=%d transfer=%llu retired=%u\n",
        created,captured,bound,published,installed,completed,(unsigned long long)transfer,retired);
    CHECK(created==0 && captured==0 && bound==0 && published==0 && installed==0 && completed==0,
        "pointer_original_raw_successor_allows_its_original_predecessor_actual_B");
    if(installed==0) {
        uint8_t needs=0;
        CHECK(cjgui_internal_renderer_finish_selection_paint_publication(token,transfer,ctx.sessionGeneration,
            r.bindingEpoch,r.proxyGeneration,r.selectionRevision,10,revision,1,&needs)==0,
            "pointer_raw_actual_owner_metadata_and_paint_are_separate");
        if(!retired)(void)cjgui_internal_renderer_selection_transfer_discard_capsule(token,transfer);
        CHECK(cjgui_internal_renderer_selection_transfer_release(token,transfer)==0,
            "pointer_raw_actual_transfer_owner_descriptor_released");
    }
    return completed==0;
}
#endif

static void DestroyAfterActualPointerOwnerSettlement(CJGuiInternalSession *ctx) {
    uint64_t token=ctx.rendererSessionToken;
    int status=cjgui_internal_renderer_destroy(token);
    fprintf(stderr,"pointer_normal_destroy_first_leaf status=%d retained=%llu terminal_completed=%d tail=%llu ack=%llu queue=%lu\n",
        status,(unsigned long long)ctx.retainedAfterCaretInputBytes,ctx.pointerTerminalCustody.completed,
        (unsigned long long)ctx.installedRangeLocalTailSequence,(unsigned long long)ctx.installedRangeObservedAckSequence,
        (unsigned long)ctx.pendingInteractions.count);
    CHECK(status==0,"pointer_completed_metadata_cannot_hold_normal_destroy_after_all_originals_and_real_ACKs");
    if(status!=0)CjguiReleaseSession(token); // Only failed fixture cleanup; never the success oracle.
}

static void PointerEndBeforeOriginalKey(id<MTLDevice> device,BOOL covered) {
    CjguiInternalSelectionTransferReceipt receipt={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&receipt);if(!ctx)return;
    uint64_t token=ctx.rendererSessionToken;
    CHECK(InstallSelectionOnSameAcceptedScene(ctx,2,2),"pointer_raw_BEGIN_actual_caret_B_installed");
    CjguiInstalledRangeState *a=ctx.installedRangeBasis;uint8_t needs=0;
    CHECK(cjgui_internal_renderer_finish_selection_paint_publication(token,a.selectionTransferId,
        ctx.sessionGeneration,a.candidate.bindingEpoch,a.proxyGeneration,a.selectionRevision,10,2,1,&needs)==0,
        "pointer_raw_BEGIN_actual_caret_owner_published");
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *node=o.nodes[1];
    CHECK([o beginPointerCaptureForNode:node atPoint:NSMakePoint(20,150)],"pointer_raw_real_BEGIN_producer");
    CjguiInternalRendererEvent begin={0};
    CHECK(cjgui_internal_renderer_pump_event(token,0,&begin)==0 && begin.kind==37,
        "pointer_raw_original_BEGIN_consumed_before_final_choice");
    uint64_t gesture=o.pointerCaptureGestureEpoch;
    CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,node,NSMakePoint(30,150),gesture) &&
        CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,node,NSMakePoint(40,150),gesture),
        "pointer_raw_real_adjacent_MOVE_coalesces_in_existing_FIFO");
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    CHECK(!o.pointerCaptureActive && ctx.pendingInteractions.lastObject.kind==39 &&
        ctx.pendingInteractions.firstObject.pointerStreamFirstSequence==2 &&
        ctx.pendingInteractions.firstObject.pointerStreamLastSequence==3,
        "pointer_raw_real_END_queued_and_capture_already_stopped");
    NSEvent *original=OriginalCommandKey(ctx,@"X",7);
    [ctx.window sendEvent:original];
    CHECK(ctx.pendingInteractions.lastObject.originalCommandKey.event==original &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"] &&
        ctx.installedRangeLocalTailSequence==ctx.installedRangeObservedAckSequence,
        "pointer_original_X_retained_before_first_system_interpretation_until_actual_END_B");

#ifdef CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY
    CjguiOriginalCommandKey *held=ctx.pendingInteractions.lastObject.originalCommandKey;
    CjguiInternalRendererEvent event={0};
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==38,
        "pointer_raw_original_merged_UPDATE_is_consumed_before_END");
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!InstallActualPointerB(ctx,update,2,covered ? 4 : 3,3,0)) {CjguiReleaseSession(token);return;}
    CHECK(held.phase==0 && !held.completedB && [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "pointer_intermediate_UPDATE_B_cannot_release_original_after_END_key");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==39 && !o.pointerCaptureActive,
        "pointer_raw_actual_END_consumed_after_capture_clear");
    uint64_t end=FreezeActualPointer(ctx,3,2,covered ? 4 : 3);
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==0 &&
        held.phase==0 && [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "pointer_actual_END_consumption_alone_does_not_interpret_before_its_final_completion");
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"Y",16)];
    if(covered) {
        CjguiInstalledRangeState *actual=ctx.installedRangeBasis;
        CHECK(cjgui_internal_renderer_complete_pointer_selection_dispatch(token,end,ctx.sessionGeneration,
            actual.candidate.windowInstanceToken,actual.candidate.contextEpoch,&lastActualPointerReceipt,
            10,3,2,4,2)==0,
            "pointer_original_END_explicit_no_change_result_covers_actual_last_UPDATE_B");
    } else if(!InstallActualPointerB(ctx,end,2,4,4,1)) {CjguiReleaseSession(token);return;}
    CjguiInstalledRangeState *b=ctx.installedRangeBasis;CjguiInternalInstalledRangeIntent intent={0};
    uint64_t completedCharge=ctx.retainedAfterCaretInputBytes;
    CHECK(cjgui_internal_renderer_destroy(token)==CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED &&
        ctx.pointerTerminalCustody==held.pointerTerminal && ctx.retainedAfterCaretInputBytes==completedCharge &&
        held.phase==0 && [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "pointer_destroy_keeps_completed_B_raw_originals_and_their_root_unchanged");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==51 && held.phase==2 &&
        cjgui_internal_renderer_claim_last_pumped_range(token,402,1,b.candidate.bindingEpoch,
            ctx.composableSceneVersion,&intent)==0 && intent.rangeStart16==2 && intent.rangeLength16==2 &&
        [o.inputProxy.string isEqualToString:@"FGXJ"],
        "pointer_original_X_first_system_interpretation_replaces_final_END_range_once");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==0 &&
        [o.inputProxy.string isEqualToString:@"FGXJ"] &&
        cjgui_internal_renderer_ack_installed_range(token,&intent,1,11)==0,
        "pointer_second_original_cannot_pass_first_real_range_ACK");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==51 &&
        [o.inputProxy.string isEqualToString:@"FGXYJ"],
        "pointer_original_X_Y_follow_same_actual_B_and_real_ACK_FIFO");
    CHECK(cjgui_internal_renderer_destroy(token)==CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED &&
        ctx.pointerTerminalCustody==held.pointerTerminal,
        "pointer_destroy_keeps_the_original_root_while_real_produced_range_is_not_yet_claimed");
    CHECK(cjgui_internal_renderer_claim_last_pumped_range(token,402,1,b.candidate.bindingEpoch,
        ctx.composableSceneVersion,&intent)==0 && intent.rangeStart16==3,
        "pointer_last_real_range_claim_remains_available_after_refused_destroy");
    CHECK(cjgui_internal_renderer_destroy(token)==CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED &&
        ctx.pointerTerminalCustody==held.pointerTerminal,
        "pointer_destroy_still_waits_for_the_genuine_owner_range_ACK");
    CHECK(cjgui_internal_renderer_ack_installed_range(token,&intent,1,12)==0,
        "pointer_last_original_actual_owner_ACK_settles_before_destroy");
#endif
    DestroyAfterActualPointerOwnerSettlement(ctx);
    CHECK(ctx.retainedAfterCaretInputBytes==0,"pointer_original_custody_close_releases_all_owned_charges");
}

static void PointerWindowDownBeforeResponderTransition(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiCaretInputSnapshot *before=CjguiCaptureCaretInputSnapshot(ctx);
    CHECK(before && CjguiInputProxyIsFirstResponder(o),"pointer_window_original_source_is_actual_before_DOWN");
    NSPoint down=[o convertPoint:NSMakePoint(20,150) toView:nil];
    NSEvent *event=[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:down modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1];
    [ctx.window sendEvent:event];
    CHECK(o.pointerCaptureActive && !CjguiInputProxyIsFirstResponder(o),
        "pointer_real_Window_DOWN_moves_responder_before_common_BEGIN");
    NSPoint up=[o convertPoint:NSMakePoint(40,150) toView:nil];
    event=[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:up modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:0];
    [ctx.window sendEvent:event];
    NSEvent *x=OriginalCommandKey(ctx,@"X",7);[ctx.window sendEvent:x];
    CHECK(!o.pointerCaptureActive && ctx.pointerTerminalCustody.originalA &&
        CjguiOriginalCommandSnapshotsEqual(before,ctx.pointerTerminalCustody.originalA) &&
        ctx.pendingInteractions.lastObject.originalCommandKey.event==x &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "pointer_actual_DOWN_source_survives_platform_focus_transition_and_END_without_priming_BEGIN");
#ifdef CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY
    CjguiInternalRendererEvent consumed={0};uint64_t token=ctx.rendererSessionToken;
    CHECK(cjgui_internal_renderer_pump_event(token,0,&consumed)==0 && consumed.kind==37,
        "pointer_real_Window_BEGIN_is_actual_common_predecessor_before_original_X");
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(begin && InstallActualPointerB(ctx,begin,2,2,2,0)) {
        CHECK(cjgui_internal_renderer_pump_event(token,0,&consumed)==0 && consumed.kind==39,
            "pointer_real_Window_END_remains_after_actual_BEGIN_install");
        uint64_t end=FreezeActualPointer(ctx,2,2,2);
        if(end && InstallActualPointerB(ctx,end,2,4,3,1)) {
            CjguiInstalledRangeState *b=ctx.installedRangeBasis;CjguiInternalInstalledRangeIntent input={0};
            CHECK(cjgui_internal_renderer_pump_event(token,0,&consumed)==0 && consumed.kind==51 &&
                cjgui_internal_renderer_claim_last_pumped_range(token,402,1,b.candidate.bindingEpoch,
                    ctx.composableSceneVersion,&input)==0 && input.rangeStart16==2 && input.rangeLength16==2 &&
                [o.inputProxy.string isEqualToString:@"FGXJ"] &&
                cjgui_internal_renderer_ack_installed_range(token,&input,1,11)==0,
                "pointer_real_Window_original_X_waits_BEGIN_and_final_END_actual_B_once");
        }
    }
#endif
    DestroyAfterActualPointerOwnerSettlement(ctx);
    CHECK(ctx.retainedAfterCaretInputBytes==0,"pointer_pre_focus_root_close_releases_all_owned_charges");
}

#ifdef CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY
static void PointerStationaryEndAfterAcquiringText(id<MTLDevice> device, BOOL keyAlreadyQueued) {
    CjguiInternalSelectionTransferReceipt receipt = {0};
    CJGuiInternalSession *ctx = PointerTerminalFixture(device, &receipt);
    if (!ctx) return;
    uint64_t token = ctx.rendererSessionToken;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target = overlay.nodes[1];
    const NSPoint point = NSMakePoint(20, 150);
    const int64_t caret = 2;
    CjguiInternalRendererEvent event = {0};
    BOOL prepared = [overlay focusCommittedNodeId:403] &&
        !CjguiCaptureCaretInputSnapshot(ctx) &&
        [overlay beginPointerCaptureForNode:target atPoint:point] &&
        cjgui_internal_renderer_pump_event(token,0,&event) == 0 && event.kind == 37;
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    CHECK(prepared && !terminal.originalA && !terminal.acquiredAtBegin &&
        [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"],
        "stationary_click_begins_at_nontext_focus_with_no_prior_text_authority");
    if (!prepared) { CjguiReleaseSession(token); return; }
    uint64_t begin = FreezeActualPointer(ctx, 1, 1, 4);
    BOOL beginInstalled = begin && InstallActualPointerB(ctx, begin, caret, caret, 2, 0);
    CHECK(beginInstalled && terminal.acquiredAtBegin && terminal.beginInstalledTransfer &&
        terminal.beginInstalledTransfer == lastActualPointerReceipt.transferId &&
        NSEqualRanges(overlay.inputProxy.selectedRange, NSMakeRange(caret, 0)) &&
        [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
        "stationary_click_begin_acquires_the_real_installed_text_choice");
    if (!beginInstalled) { CjguiReleaseSession(token); return; }

    [overlay endPointerCaptureAtPoint:point cancelled:NO];
    CHECK(CjguiPointerMayAcquireOriginalKeySource(terminal) &&
        cjgui_internal_renderer_pump_event(token,0,&event) == 0 && event.kind == 39,
        "stationary_click_end_is_the_immediate_same_point_FIFO_successor");
    uint64_t end = FreezeActualPointer(ctx, 2, caret, caret);
    if (!end) { CjguiReleaseSession(token); return; }
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    CjguiInternalSelectionTransferReceipt installed = lastActualPointerReceipt;
    uint64_t installedTransfer = terminal.beginInstalledTransfer;
    NSEvent *first = OriginalCommandKey(ctx, @"X", 7);
    CjguiOriginalCommandKey *queued = nil;
    if (keyAlreadyQueued) {
        [ctx.window sendEvent:first];
        queued = ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(queued.event == first && queued.pointerTerminal == terminal && queued.phase == 0 &&
            !queued.completedB && [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
            "stationary_end_retains_original_first_key_before_completion");
    }
    CjguiInternalRendererStatus (^complete)(uint64_t, int64_t) = ^CjguiInternalRendererStatus(
        uint64_t identity, int64_t choice) {
        return cjgui_internal_renderer_complete_pointer_selection_dispatch(token, identity,
            ctx.sessionGeneration, basis.candidate.windowInstanceToken, basis.candidate.contextEpoch,
            &installed, 10, 2, choice, choice, 2);
    };

    CHECK(complete(end + 1, caret) == CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
        complete(end, caret + 1) == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !terminal.completed,
        "stationary_end_cannot_cover_a_different_pointer_identity_or_choice");
    CjguiCaretInputSnapshot *acquired = terminal.acquiredAtBegin;
    terminal.acquiredAtBegin = nil;
    CHECK(complete(end, caret) == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !terminal.completed,
        "stationary_end_cannot_acquire_an_unproved_begin_source");
    terminal.acquiredAtBegin = acquired;
    uint64_t sequence = acquired.acceptedSequence;
    acquired.acceptedSequence = sequence + 1;
    CHECK(complete(end, caret) == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !terminal.completed,
        "stationary_end_cannot_cover_a_different_acknowledged_sequence");
    acquired.acceptedSequence = sequence;
    terminal.beginInstalledTransfer = installedTransfer + 1;
    CHECK(complete(end, caret) == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !terminal.completed,
        "stationary_end_cannot_cover_a_different_begin_installation");
    terminal.beginInstalledTransfer = installedTransfer;

    int completed = complete(end, caret);
    CHECK(completed == 0 && terminal.completed && !terminal.refusalReason &&
        terminal.actualB && terminal.branch.origin == acquired &&
        ctx.selectionReceiptTransferId == installedTransfer &&
        NSEqualRanges(overlay.inputProxy.selectedRange, NSMakeRange(caret, 0)),
        "stationary_acquired_begin_choice_certifies_end_without_a_second_installation");
    if (completed != 0) (void)cjgui_internal_renderer_refuse_pointer_selection_dispatch(token, end);

    if (keyAlreadyQueued) {
        CHECK(queued.completedB && queued.completedB == terminal.actualB && queued.phase == 0 &&
            [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
            "stationary_end_releases_the_queued_original_only_after_the_exact_begin_choice");
    } else {
        [ctx.window sendEvent:first];
    }
    CjguiInternalInstalledRangeIntent intent = {0};
    BOOL delivered = cjgui_internal_renderer_pump_event(token,0,&event) == 0 && event.kind == 51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token,402,1,basis.candidate.bindingEpoch,
            ctx.composableSceneVersion,&intent) == 0;
    CHECK(delivered && intent.rangeStart16 == caret && intent.rangeLength16 == 0 &&
        [overlay.inputProxy.string isEqualToString:@"FGXHIJ"] &&
        cjgui_internal_renderer_ack_installed_range(token,&intent,1,11) == 0,
        "stationary_end_original_first_key_is_interpreted_at_begin_caret_once");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event) == 0 && !event.kind &&
        [overlay.inputProxy.string isEqualToString:@"FGXHIJ"], "stationary_end_first_original_is_never_replayed");
    DestroyAfterActualPointerOwnerSettlement(ctx);
    CHECK(ctx.retainedAfterCaretInputBytes == 0, "stationary_end_retires_all_original_key_charges");
}

typedef NS_ENUM(uint8_t, PointerRebindPreviousReceipt) {
    PointerRebindReceiptReleased, PointerRebindReceiptWrongRelease, PointerRebindReceiptStillLive,
};

static void PointerStationaryEndAfterTextRebind(id<MTLDevice> device, PointerRebindPreviousReceipt retiring,
    BOOL keyAlreadyQueued) {
    CjguiInternalSelectionTransferReceipt receipt = {0};
    CJGuiInternalSession *ctx = PointerTerminalFixture(device, &receipt);
    if (!ctx) return;
    uint64_t token = ctx.rendererSessionToken;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *oldBasis = ctx.installedRangeBasis;
    NSData *oldBody = [oldBasis.sourceUtf8 copy];
    CHECK(receipt.transferId && receipt.bindingEpoch == ctx.ownedTextSessionBindingEpoch &&
        ctx.selectionReceiptOwnerVersion == 10 && ctx.selectionReceiptOwnerRevision == 1,
        "rebind_stationary_click_starts_with_an_actual_old_owner_receipt");
    CHECK([overlay focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx),
        "rebind_stationary_click_starts_with_nontext_focus");

    if (retiring != PointerRebindReceiptStillLive) {
        uint64_t oldBinding = receipt.bindingEpoch;
        uint64_t releaseBinding = retiring == PointerRebindReceiptReleased ? oldBinding : oldBinding + 1;
        CHECK(cjgui_internal_renderer_release_installed_range(token, oldBasis.candidate.windowInstanceToken,
                releaseBinding) == 0 &&
            cjgui_internal_renderer_set_composable_owned_text_session(token, 0, -1, 0, oldBinding + 1, 0) == 0 &&
            cjgui_internal_renderer_set_composable_owned_text_session(token, 401, 1,
                CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT, oldBinding + 2, 1) == 0 &&
            ctx.selectionReceiptBindingEpoch == oldBinding && ctx.selectionReceiptTransferId == receipt.transferId &&
            ctx.installedRangeBasis == (retiring == PointerRebindReceiptReleased ? nil : oldBasis),
            "rebind_stationary_click_has_a_new_binding_and_the_previous_receipt_is_still_recorded");
        BOOL staged = cjgui_internal_renderer_configure_composable_scene(token, 2, 3) == 0 &&
            CjguiConfigureComposableCommandMenuOnMain(token, 2, 0) == 0;
        CJGuiInternalComposableSceneNode *target = CjguiCloneComposableSceneNode(ctx, overlay.nodes[1], 1, 2);
        target.value = @"JKLMN";
        ctx.stagedComposableNodes[1] = target;
        BOOL sceneAccepted = staged && CjguiCommitComposableSceneOnMain(token) == 0 &&
            ctx.composableSceneVersion == 2;
        CHECK(sceneAccepted,
            "rebind_stationary_click_new_document_text_is_accepted_at_the_reused_node");
        if (!sceneAccepted) { CjguiReleaseSession(token); return; }
        [overlay setNodesFromProjection:ctx.view.composableNodes];
    }

    const NSPoint point = NSMakePoint(20, 150);
    const int64_t caret = 2;
    CjguiInternalRendererEvent event = {0};
    BOOL dispatched = [overlay beginPointerCaptureForNode:overlay.nodes[1] atPoint:point];
    [overlay endPointerCaptureAtPoint:point cancelled:NO];
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    dispatched = dispatched && CjguiPointerMayAcquireOriginalKeySource(terminal) &&
        cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 37;
    CHECK(dispatched, "rebind_stationary_actual_BEGIN_and_END_enter_one_native_FIFO_before_first_install");
    if (!dispatched) { CjguiReleaseSession(token); return; }
    uint64_t begin = 0;
    int beginStatus = FreezeActualPointerStatus(ctx, 0, 0, 0, &begin);
    if (retiring != PointerRebindReceiptReleased) {
        CHECK(beginStatus == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !begin && !terminal.acquiredAtBegin,
            retiring == PointerRebindReceiptWrongRelease ? "rebind_stationary_wrong_release_cannot_admit_stale_receipt" :
                "rebind_stationary_live_old_owner_cannot_admit_wrong_revision");
        CjguiReleaseSession(token);
        return;
    }

    CHECK(beginStatus == 0 && begin,
        "rebind_stationary_BEGIN_admits_only_the_exact_retired_receipt_and_current_target");
    if (!begin) { CjguiReleaseSession(token); return; }
    NSEvent *first = OriginalCommandKey(ctx, @"X", 7);
    CjguiOriginalCommandKey *queued = nil;
    if (keyAlreadyQueued) {
        [ctx.window sendEvent:first];
        queued = ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(queued.event == first && queued.pointerTerminal == terminal && !queued.completedB,
            "rebind_stationary_original_key_waits_before_the_new_document_is_installed");
    }
    BOOL installed = InstallActualPointerB(ctx, begin, caret, caret, 1, 0);
    CHECK(installed && terminal.acquiredAtBegin && terminal.beginInstalledTransfer == lastActualPointerReceipt.transferId &&
        terminal.beginInstalledTransfer != receipt.transferId && [overlay.inputProxy.string isEqualToString:@"JKLMN"] &&
        [oldBasis.sourceUtf8 isEqualToData:oldBody],
        "rebind_stationary_BEGIN_acquires_only_the_new_body_and_preserves_the_retired_body");
    if (!installed || !terminal.acquiredAtBegin) { CjguiReleaseSession(token); return; }
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 39,
        "rebind_stationary_original_END_precedes_the_original_key");
    uint64_t end = FreezeActualPointer(ctx, 1, caret, caret);
    if (!end) { CjguiReleaseSession(token); return; }
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    CjguiInternalSelectionTransferReceipt installedReceipt = lastActualPointerReceipt;
    CHECK(cjgui_internal_renderer_complete_pointer_selection_dispatch(token, end, ctx.sessionGeneration,
        basis.candidate.windowInstanceToken, basis.candidate.contextEpoch, &installedReceipt, 10, 1,
        caret, caret, 2) == 0 && terminal.completed && terminal.actualB &&
        terminal.branch.origin == terminal.acquiredAtBegin &&
        ctx.selectionReceiptTransferId == terminal.beginInstalledTransfer,
        "rebind_stationary_END_covers_the_exact_new_BEGIN_installation");
    if (keyAlreadyQueued) {
        CHECK(queued.completedB == terminal.actualB && queued.phase == 0 &&
            [overlay.inputProxy.string isEqualToString:@"JKLMN"],
            "rebind_stationary_END_releases_the_original_key_with_the_new_actual_owner_only");
    } else {
        [ctx.window sendEvent:first];
    }
    CjguiInternalInstalledRangeIntent intent = {0};
    BOOL delivered = cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token, 402, 1, basis.candidate.bindingEpoch,
            ctx.composableSceneVersion, &intent) == 0;
    CHECK(delivered && intent.rangeStart16 == caret && intent.rangeLength16 == 0 &&
        [overlay.inputProxy.string isEqualToString:@"JKXLMN"] &&
        cjgui_internal_renderer_ack_installed_range(token, &intent, 1, 11) == 0,
        "rebind_stationary_original_key_writes_once_in_the_new_document_only");
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && !event.kind &&
        [oldBasis.sourceUtf8 isEqualToData:oldBody] && [overlay.inputProxy.string isEqualToString:@"JKXLMN"],
        "rebind_stationary_original_key_has_no_duplicate_and_the_old_bytes_stay_intact");
    DestroyAfterActualPointerOwnerSettlement(ctx);
    CHECK(ctx.retainedAfterCaretInputBytes == 0, "rebind_stationary_close_releases_the_original_key_charge");
}

typedef NS_ENUM(uint8_t, PointerEarlyEndBoundary) {
    PointerEarlyEndAdjacent, PointerEarlyEndWithoutBeginProof, PointerEarlyEndDifferentPoint,
    PointerEarlyEndInterveningMove, PointerEarlyEndChangedBinding,
};

static void PointerEndBeforeBeginInstall(id<MTLDevice> device, PointerEarlyEndBoundary boundary,
    BOOL keyAlreadyQueued) {
    CjguiInternalSelectionTransferReceipt priorReceipt = {0};
    CJGuiInternalSession *ctx = PointerTerminalFixture(device, &priorReceipt);
    if (!ctx) return;
    uint64_t token = ctx.rendererSessionToken;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target = overlay.nodes[1];
    CjguiInternalRendererEvent event = {0};
    const NSPoint point = NSMakePoint(20, 150);
    const int64_t caret = 2;
    BOOL started = [overlay focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [overlay beginPointerCaptureForNode:target atPoint:point] &&
        cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 37;
    CHECK(started, "early_end_starts_on_real_BEGIN_without_an_actual_text_source");
    if (!started) { CjguiReleaseSession(token); return; }
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    uint64_t begin = boundary == PointerEarlyEndWithoutBeginProof ? 0 : FreezeActualPointer(ctx, 1, 1, 4);
    CjguiPointerSelectionDispatchProof *priorProof = ctx.pointerSelectionDispatch;
    CHECK(boundary == PointerEarlyEndWithoutBeginProof ? !priorProof :
        begin && priorProof.identity == begin && priorProof.original == terminal.originalBegin &&
        priorProof.acquisitionBinding == priorReceipt.bindingEpoch &&
        priorProof.acquisitionPrecedingTransfer == priorReceipt.transferId && !priorProof.source,
        "early_end_has_only_the_dequeued_BEGIN_proof_before_installation");
    if (boundary == PointerEarlyEndChangedBinding) {
        CHECK(cjgui_internal_renderer_set_composable_owned_text_session(token, ctx.ownedTextSessionNodeId,
            ctx.ownedTextSessionResourceId, ctx.ownedTextSessionNodeKind,
            priorReceipt.bindingEpoch + 1, 1) == 0,
            "early_end_new_binding_landed_between_original_edges");
    }
    if (boundary == PointerEarlyEndInterveningMove) {
        CHECK(CjguiEnqueueComposableCapturedPointerInteraction(ctx, 38, target, point,
            overlay.pointerCaptureGestureEpoch), "early_end_intervening_UPDATE_is_in_the_actual_FIFO");
    }
    NSPoint endPoint = boundary == PointerEarlyEndDifferentPoint ? NSMakePoint(30, 150) : point;
    [overlay endPointerCaptureAtPoint:endPoint cancelled:NO];
    NSEvent *first = OriginalCommandKey(ctx, @"X", 7);
    CjguiOriginalCommandKey *queued = nil;
    CjguiOriginalCommandKey *undoDown = nil;
    CjguiOriginalCommandKey *undoUp = nil;
    if (keyAlreadyQueued) {
        [ctx.window sendEvent:first];
        queued = ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(queued.event == first && queued.pointerTerminal == terminal && !queued.completedB &&
            ctx.selectionReceiptTransferId == priorReceipt.transferId,
            "early_end_original_key_waits_before_END_and_before_any_new_install");
        NSEvent *(^undo)(NSEventType) = ^NSEvent *(NSEventType type) {
            return [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
                timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber
                context:nil characters:@"z" charactersIgnoringModifiers:@"z" isARepeat:NO keyCode:6];
        };
        NSEvent *downEvent = undo(NSEventTypeKeyDown);
        [ctx.window sendEvent:downEvent];
        undoDown = ctx.pendingInteractions.lastObject.originalCommandKey;
        NSEvent *upEvent = undo(NSEventTypeKeyUp);
        [ctx.window sendEvent:upEvent];
        undoUp = ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(undoDown.event == downEvent && undoUp.event == upEvent &&
            undoDown.pointerTerminal == terminal && undoUp.pointerTerminal == terminal &&
            !undoDown.declaration && !undoUp.declaration,
            "early_end_original_undo_follower_edges_really_queue_without_a_live_declaration");
    }
    if (boundary == PointerEarlyEndInterveningMove) {
        CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 38,
            "early_end_intervening_UPDATE_consumes_its_own_ordinal");
    }
    BOOL ended = cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 39;
    CHECK(ended && ctx.pumpedPointerInteraction == terminal.originalEnd &&
        !CjguiCaptureCaretInputSnapshot(ctx) && !terminal.acquiredAtBegin &&
        ctx.selectionReceiptTransferId == priorReceipt.transferId,
        "early_end_actual_END_is_dequeued_before_BEGIN_installs_any_text");
    if (!ended) { CjguiReleaseSession(token); return; }
    uint64_t end = 0;
    int status = FreezeActualPointerStatus(ctx, 1, 1, 4, &end);
    if (boundary != PointerEarlyEndAdjacent) {
        CHECK(status == CJGUI_INTERNAL_RENDERER_SCENE_STALE && !end && !terminal.completed,
            "early_end_rejects_missing_BEGIN_proof_or_different_point_ordinal_or_binding");
        CjguiReleaseSession(token);
        return;
    }
    CHECK(status == 0 && end && end != begin,
        "early_end_admits_the_adjacent_stationary_END_using_the_uninstalled_BEGIN_proof");
    if (!end) { CjguiReleaseSession(token); return; }
    BOOL installed = InstallActualPointerB(ctx, end, caret, caret, 2, 1);
    CHECK(installed && terminal.completed && terminal.actualB &&
        ctx.selectionReceiptTransferId == lastActualPointerReceipt.transferId &&
        ctx.selectionReceiptTransferId != priorReceipt.transferId &&
        [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
        "early_end_only_the_exact_END_installation_releases_the_original_key");
    if (!installed || !terminal.completed) { CjguiReleaseSession(token); return; }
    if (keyAlreadyQueued) {
        CHECK(queued.completedB == terminal.actualB && !queued.phase,
            "early_end_held_key_has_the_exact_new_installed_B");
        CHECK(undoDown.refusalReason.length && undoUp.refusalReason.length &&
            !undoDown.completedB && !undoUp.completedB,
            "early_end_down_and_up_without_a_command_predecessor_get_no_new_text_authority");
    } else {
        [ctx.window sendEvent:first];
    }
    CjguiInternalInstalledRangeIntent intent = {0};
    BOOL delivered = cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token, 402, 1,
            lastActualPointerReceipt.bindingEpoch, ctx.composableSceneVersion, &intent) == 0;
    CHECK(delivered && intent.rangeStart16 == caret && intent.rangeLength16 == 0 &&
        [overlay.inputProxy.string isEqualToString:@"FGXHIJ"] &&
        cjgui_internal_renderer_ack_installed_range(token, &intent, 1, 11) == 0,
        "early_end_original_first_key_writes_at_the_new_caret_once");
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && !event.kind &&
        [overlay.inputProxy.string isEqualToString:@"FGXHIJ"], "early_end_no_duplicate_original_key");
    DestroyAfterActualPointerOwnerSettlement(ctx);
    CHECK(ctx.retainedAfterCaretInputBytes == 0, "early_end_normal_close_releases_all_original_key_charges");
}
#endif

// Insert before main in composable_pointer_terminal_original_key_production_test.m.
// Uses its existing real renderer fixture; invoke with an offscreen test window.
// A missing original BEGIN text source is the observed 886651 condition.
static void PointerDragEndAfterAcquiringText(id<MTLDevice> device, BOOL covered) {
    CjguiInternalSelectionTransferReceipt receipt = {0};
    CJGuiInternalSession *ctx = PointerTerminalFixture(device, &receipt);
    if (!ctx) return;
    uint64_t token = ctx.rendererSessionToken;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target = overlay.nodes[1];
    CjguiInternalRendererEvent event = {0};
    BOOL prepared = [overlay focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [overlay beginPointerCaptureForNode:target atPoint:NSMakePoint(20, 150)] &&
        cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 37;
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    CHECK(prepared && !terminal.originalA &&
          [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"],
          "drag_end_starts_without_prior_text_authority");
    if (!prepared) { CjguiReleaseSession(token); return; }
    uint64_t begin = FreezeActualPointer(ctx, 1, 1, 4);
    if (!begin || !InstallActualPointerB(ctx, begin, 2, 2, 2, 0)) {
        CjguiReleaseSession(token); return;
    }
    uint64_t gesture = overlay.pointerCaptureGestureEpoch;
    BOOL moved = CjguiEnqueueComposableCapturedPointerInteraction(ctx, 38, target,
        NSMakePoint(30, 150), gesture) && CjguiEnqueueComposableCapturedPointerInteraction(ctx, 38,
        target, NSMakePoint(40, 150), gesture);
    [overlay endPointerCaptureAtPoint:NSMakePoint(40, 150) cancelled:NO];
    CHECK(moved && !overlay.pointerCaptureActive && ctx.pendingInteractions.lastObject.kind == 39,
          "drag_end_real_updates_and_up_entered_fifo");
    uint64_t originalGesture = terminal.originalEnd.pointerStreamBindingEpoch;
    terminal.originalEnd.pointerStreamBindingEpoch = originalGesture + 1;
    NSUInteger queuedBeforeWrongGesture = ctx.pendingInteractions.count;
    [ctx.window sendEvent:OriginalCommandKey(ctx, @"q", 12)];
    CHECK(ctx.pendingInteractions.count == queuedBeforeWrongGesture &&
          [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
          "drag_end_different_gesture_cannot_hold_or_apply_original_key");
    terminal.originalEnd.pointerStreamBindingEpoch = originalGesture;
    NSEvent *first = OriginalCommandKey(ctx, @"t", 17);
    [ctx.window sendEvent:first];
    CjguiOriginalCommandKey *held = ctx.pendingInteractions.lastObject.originalCommandKey;
    BOOL retained = held && held.event == first && held.pointerTerminal == terminal &&
        held.phase == 0 && !held.completedB && [overlay.inputProxy.string isEqualToString:@"FGHIJ"];
    CHECK(retained, "drag_end_first_original_t_retained_until_final_actual_selection");
    if (!retained) { CjguiReleaseSession(token); return; }
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 38,
          "drag_end_original_update_consumed_first");
    uint64_t update = FreezeActualPointer(ctx, 2, 2, 2);
    if (!update || !InstallActualPointerB(ctx, update, 2, covered ? 4 : 3, 3, 0)) {
        CjguiReleaseSession(token); return;
    }
    CHECK(!held.completedB && held.phase == 0 && [overlay.inputProxy.string isEqualToString:@"FGHIJ"],
          "drag_end_intermediate_selection_cannot_release_original_t");
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 39,
          "drag_end_actual_up_consumed");
    uint64_t end = FreezeActualPointer(ctx, 3, 2, covered ? 4 : 3);
    if (!end) { CjguiReleaseSession(token); return; }
    if (covered) {
        CjguiInstalledRangeState *actual = ctx.installedRangeBasis;
        CjguiCaretInputSnapshot *readback = CjguiCaptureCaretInputSnapshot(ctx);
        CjguiPointerSelectionDispatchProof *proof = ctx.pointerSelectionDispatch;
        fprintf(stderr, "drag_end_covered_probe source=%d actual=%d current=%d equal=%d version=%lld revision=%lld choice=%lld:%lld\n",
            proof.source != nil, readback != nil, CjguiCaretSnapshotMatchesActual(ctx, readback),
            CjguiOriginalCommandSnapshotsEqual(proof.source, readback), (long long)proof.ownerVersion,
            (long long)proof.ownerRevision, (long long)proof.anchor, (long long)proof.focus);
        CjguiInternalSelectionTransferReceipt wrong = lastActualPointerReceipt;
        wrong.transferId++;
        CHECK(cjgui_internal_renderer_complete_pointer_selection_dispatch(token, end + 1,
                ctx.sessionGeneration, actual.candidate.windowInstanceToken, actual.candidate.contextEpoch,
                &lastActualPointerReceipt, 10, 3, 2, 4, 2) == CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
              cjgui_internal_renderer_complete_pointer_selection_dispatch(token, end,
                ctx.sessionGeneration, actual.candidate.windowInstanceToken, actual.candidate.contextEpoch,
                &lastActualPointerReceipt, 10, 3, 2, 3, 2) == CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
              cjgui_internal_renderer_complete_pointer_selection_dispatch(token, end,
                ctx.sessionGeneration, actual.candidate.windowInstanceToken, actual.candidate.contextEpoch,
                &wrong, 10, 3, 2, 4, 2) != CJGUI_INTERNAL_RENDERER_OK && !terminal.completed && !held.completedB,
              "drag_end_covered_rejects_wrong_dispatch_choice_and_receipt");
        int completed = cjgui_internal_renderer_complete_pointer_selection_dispatch(token, end,
            ctx.sessionGeneration, actual.candidate.windowInstanceToken, actual.candidate.contextEpoch,
            &lastActualPointerReceipt, 10, 3, 2, 4, 2);
        fprintf(stderr, "drag_end_covered_completion status=%d completed=%d reason=%s\n", completed,
            terminal.completed, terminal.refusalReason.UTF8String ?: "-");
        CHECK(completed == 0 && terminal.completed,
              "drag_end_unchanged_last_update_is_certified_without_new_installation");
        if (completed != 0 || !terminal.completed) { CjguiReleaseSession(token); return; }
    } else if (!InstallActualPointerB(ctx, end, 2, 4, 4, 1)) {
        CjguiReleaseSession(token); return;
    }
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    CjguiInternalInstalledRangeIntent intent = {0};
    BOOL delivered = terminal.completed && held.completedB == terminal.actualB &&
        cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && event.kind == 51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token, 402, 1, basis.candidate.bindingEpoch,
            ctx.composableSceneVersion, &intent) == 0;
    CHECK(delivered && intent.rangeStart16 == 2 && intent.rangeLength16 == 2 &&
          [overlay.inputProxy.string isEqualToString:@"FGtJ"] &&
          cjgui_internal_renderer_ack_installed_range(token, &intent, 1, 11) == 0,
          "drag_end_first_original_t_replaces_final_selection_once");
    CHECK(cjgui_internal_renderer_pump_event(token, 0, &event) == 0 && !event.kind &&
          [overlay.inputProxy.string isEqualToString:@"FGtJ"], "drag_end_no_duplicate_original_t");
    DestroyAfterActualPointerOwnerSettlement(ctx);
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    pointerFixtureOffscreen = getenv("CJGUI_POINTER_TERMINAL_OFFSCREEN") != NULL;
    Method keyWindow = NULL;
    if (pointerFixtureOffscreen) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        keyWindow = class_getInstanceMethod(NSApplication.class, @selector(keyWindow));
        pointerFixtureOriginalKeyWindow = method_setImplementation(keyWindow, (IMP)PointerFixtureKeyWindow);
    }
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    CHECK(device != nil, "pointer_raw_real_Metal_device");
    if (device) {
        if (!getenv("CJGUI_POINTER_TERMINAL_STATIONARY_ONLY")) {
            PointerEndBeforeOriginalKey(device,NO);
            PointerEndBeforeOriginalKey(device,YES);
            if (pointerFixtureOffscreen) {
                fprintf(stderr, "SKIP pointer_real_Window_DOWN_requires_a_visible_window\n");
            } else { PointerWindowDownBeforeResponderTransition(device); }
        }
#ifdef CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY
        PointerDragEndAfterAcquiringText(device, NO);
        PointerDragEndAfterAcquiringText(device, YES);
        PointerStationaryEndAfterAcquiringText(device, NO);
        PointerStationaryEndAfterAcquiringText(device, YES);
        PointerStationaryEndAfterTextRebind(device, PointerRebindReceiptReleased, NO);
        PointerStationaryEndAfterTextRebind(device, PointerRebindReceiptReleased, YES);
        PointerStationaryEndAfterTextRebind(device, PointerRebindReceiptWrongRelease, NO);
        PointerStationaryEndAfterTextRebind(device, PointerRebindReceiptStillLive, NO);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndAdjacent, NO);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndAdjacent, YES);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndWithoutBeginProof, NO);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndDifferentPoint, NO);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndInterveningMove, NO);
        PointerEndBeforeBeginInstall(device, PointerEarlyEndChangedBinding, NO);
#endif
    }
    if (keyWindow) {
        pointerFixtureKeyWindow = nil;
        method_setImplementation(keyWindow, pointerFixtureOriginalKeyWindow);
    }
    return failures ? 1 : 0;
} }
