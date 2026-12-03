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
static BOOL injectMoveOldBranchQueue,moveOldBranchWasRetired;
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
            if(q.originalCommandKey && !q.originalCommandKey.completedB) {
                BOOL laterMove=q.originalCommandKey.dependency==CjguiOriginalKeyPointerMove &&
                    q.originalCommandKey.pointerPredecessor!=ctx.selectionTransferCapsule.pointerSelectionDispatch.original;
                BOOL matches=CjguiOriginalKeyWaitsForB(ctx,q,ctx.selectionTransferCapsule);
                CHECK(laterMove ? !matches : matches,
                    "pointer_actual_predecessor_and_raw_share_the_same_Present_Finalizing_proof");
            }
    }
    int installed=published==0 ? cjgui_internal_renderer_selection_transfer_install_b_retiring(token,transfer,&r,&retired) : -1;
    if(installed==0)lastActualPointerReceipt=r;
    CjguiCaretInputBranch *oldBranch=nil;CJGuiInternalQueuedInteraction *oldInteraction=nil;
    if(installed==0 && injectMoveOldBranchQueue) {
        injectMoveOldBranchQueue=NO;
        oldBranch=[CjguiCaretInputBranch new];oldBranch.valid=YES;ctx.caretInputBranch=oldBranch;
        oldInteraction=[[CJGuiInternalQueuedInteraction alloc] initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE
            recordIndex:0 selectionStart:0 selectionEnd:0 formText:@"" nodeId:402 projectionVersion:ctx.composableSceneVersion
            resourceId:1 nodeKind:CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT];
        oldInteraction.caretInputBranch=oldBranch;[ctx.pendingInteractions addObject:oldInteraction];
    }
    int completed=installed==0 ? cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity,
        ctx.sessionGeneration,c.sourceWindowInstanceToken,c.sourceContextEpoch,&r,10,revision,anchor,focus,coversEnd) : -1;
    if(oldInteraction)moveOldBranchWasRetired=!oldBranch.valid &&
        [ctx.pendingInteractions indexOfObjectIdenticalTo:oldInteraction]==NSNotFound;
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

static void PointerHeldMoveUnchangedAndRefused(id<MTLDevice> device,int mode) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    CHECK(started,"held_move_receipt_actual_begin_without_old_text");
    if(!started){CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    NSEvent *t=OriginalCommandKey(ctx,@"t",17);[ctx.window sendEvent:t];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    CHECK(moved && key.event==t && [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "held_move_receipt_original_key_waits_without_old_caret_edit");
    if(!key || key.event!=t){CjguiReleaseSession(token);return;}
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==38,
        "held_move_receipt_exact_update_consumed");
    CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,
        .gesture=q.pointerStreamBindingEpoch,.first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,
        .previous=q.pointerStreamPreviousSequence,.coordinate=q.coordinateEpoch,.scene=q.projectionVersion,
        .nodeId=q.nodeId,.resourceId=q.resourceId,.nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
    if(mode==1) {
        CjguiInternalPointerSelectionOrigin wrong=origin;wrong.last++;
        CHECK(cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&wrong)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            !key.refusalReason,"held_move_wrong_sequence_cannot_refuse_original");
        wrong=origin;wrong.gesture++;
        CHECK(cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&wrong)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            !key.refusalReason,"held_move_wrong_gesture_cannot_refuse_original");
        wrong=origin;wrong.nodeId++;
        CHECK(cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&wrong)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            !key.refusalReason,"held_move_wrong_node_cannot_refuse_original");
        // A missing/mismatched coordinate sideband is not acceptance proof;
        // the remaining exact FIFO identity is sufficient only to refuse.
        origin.coordinate=0;
        CHECK(cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin)==0 &&
            key.refusalReason && !key.completedB && !o.pointerCaptureActive,
            "held_move_missing_coordinate_only_refuses_exact_key_and_cancels_capture");
        NSEvent *shortcut=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:ctx.window.windowNumber context:nil characters:@"s" charactersIgnoringModifiers:@"s"
            isARepeat:NO keyCode:1];
        CHECK(CjguiRetainOriginalCommandKey(ctx,shortcut,NO)==0,
            "held_refused_placeholder_does_not_swallow_independent_shortcut");
        CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==40 &&
            [o.inputProxy.string isEqualToString:@"FGHIJ"],"held_move_refusal_retires_key_without_write");
        [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
        CHECK(!o.pointerCaptureActive && [o.inputProxy.string isEqualToString:@"FGtHIJ"],
            "held_refused_move_first_new_key_uses_current_client_once");
        [ctx.window sendEvent:OriginalCommandKey(ctx,@"y",16)];
        CHECK([o.inputProxy.string isEqualToString:@"FGtyHIJ"],
            "held_refused_move_allows_subsequent_normal_text_after_cancel");
    } else {
        uint64_t identity=FreezeActualPointer(ctx,2,2,2);
        CjguiInstalledRangeState *b=ctx.installedRangeBasis;
        if(mode==2) {
            uint64_t priorNode=ctx.pointerTerminalCustody.originalBegin.nodeId;
            ctx.pointerTerminalCustody.originalBegin.nodeId=priorNode+1;
            int status=cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity,ctx.sessionGeneration,
                b.candidate.windowInstanceToken,b.candidate.contextEpoch,&lastActualPointerReceipt,10,2,2,2,0);
            ctx.pointerTerminalCustody.originalBegin.nodeId=priorNode;
            CHECK(status==0 && !key.completedB && key.refusalReason,
                "held_move_completed_mismatched_proof_refuses_instead_of_stranding_key");
            CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==40 &&
                [o.inputProxy.string isEqualToString:@"FGHIJ"],
                "held_move_mismatched_completion_retires_without_write");
            CjguiReleaseSession(token);return;
        }
        CHECK(identity && cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity+1,ctx.sessionGeneration,
            b.candidate.windowInstanceToken,b.candidate.contextEpoch,&lastActualPointerReceipt,10,2,2,2,0)==
            CJGUI_INTERNAL_RENDERER_SCENE_STALE && !key.completedB,
            "held_move_unchanged_wrong_identity_cannot_release_original");
        CHECK(cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity,ctx.sessionGeneration,
            b.candidate.windowInstanceToken,b.candidate.contextEpoch,&lastActualPointerReceipt,10,2,2,3,0)==
            CJGUI_INTERNAL_RENDERER_SCENE_STALE && !key.completedB,
            "held_move_unchanged_wrong_choice_cannot_release_original");
        CHECK(cjgui_internal_renderer_complete_pointer_selection_dispatch(token,identity,ctx.sessionGeneration,
            b.candidate.windowInstanceToken,b.candidate.contextEpoch,&lastActualPointerReceipt,10,2,2,2,0)==0 &&
            key.completedB,"held_move_exact_unchanged_actual_receipt_releases_original");
        CjguiInternalInstalledRangeIntent intent={0};
        BOOL delivered=cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==51 &&
            cjgui_internal_renderer_claim_last_pumped_range(token,402,1,b.candidate.bindingEpoch,
                ctx.composableSceneVersion,&intent)==0;
        CHECK(delivered && intent.rangeStart16==2 && intent.rangeLength16==0 &&
            [o.inputProxy.string isEqualToString:@"FGtHIJ"],"held_move_unchanged_t_interpreted_exactly_once");
        if(delivered)CHECK(cjgui_internal_renderer_ack_installed_range(token,&intent,1,11)==0,
            "held_move_unchanged_real_edit_ack");
    }
    CjguiReleaseSession(token);
}

// The simulated input-context callback exercises the same NSTextInputClient
// marked-text path as an original key. It is not a system-IME window test.
static void PointerHeldMoveMarkedSource(id<MTLDevice> device,int mode) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    CHECK(started,"held_marked_actual_begin");
    if(!started){CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    if(mode==2)[ctx.window sendEvent:OriginalCommandKey(ctx,@"n",45)];
    CHECK(moved && key && cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==38,
        "held_marked_original_move_before_original_key");
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)OriginalContextHandle);
    originalCallbackFault=6;
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(e.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION &&
        o.inputProxy.hasMarkedText && ctx.pointerTerminalCustody.markedCompositionId &&
        ctx.pointerTerminalCustody.markedSource==key.branch.result &&
        [o.inputProxy.string isEqualToString:@"FG候J"],
        "held_marked_system_callback_uses_exact_move_source_and_selection");
    if(mode==0) {
        [o cancelActiveComposition];
        CHECK(!o.inputProxy.hasMarkedText && [o.inputProxy.string isEqualToString:@"FGHIJ"],
            "held_marked_cancel_restores_original_body");
    } else if(mode==1) {
        [o.inputHost insertText:@"天" replacementRange:NSMakeRange(NSNotFound,0)];
        CHECK(!o.inputProxy.hasMarkedText && [o.inputProxy.string isEqualToString:@"FG天J"],
            "held_marked_commit_replaces_only_original_move_selection");
    } else {
        uint64_t oldBinding=ctx.ownedTextSessionBindingEpoch;
        CHECK(cjgui_internal_renderer_set_composable_owned_text_session(token,402,1,
            CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT,oldBinding+1,1)==0,
            "held_marked_binding_change_admitted");
        int before=originalContextCalls;
        (void)cjgui_internal_renderer_pump_event(token,0,&e);
        CHECK(originalContextCalls==before && [o.inputProxy.string isEqualToString:@"FG候J"],
            "held_marked_old_binding_cannot_interpret_successor");
    }
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);
    CjguiReleaseSession(token);
}

static void PointerHeldMoveNestedPumpBeforeFreeze(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_early_pump_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    CHECK(moved && key && cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==38,
        "held_early_pump_move_is_real_predecessor");
    CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,
        .gesture=q.pointerStreamBindingEpoch,.first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,
        .previous=q.pointerStreamPreviousSequence,.coordinate=q.coordinateEpoch,.scene=q.projectionVersion,
        .nodeId=q.nodeId,.resourceId=q.resourceId,.nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && !e.kind && !key.refusalReason &&
        !key.completedB && [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "held_early_nested_pump_does_not_prematurely_refuse_or_interpret");
    uint64_t identity=0;
    CHECK(cjgui_internal_renderer_freeze_pointer_selection_dispatch(token,&origin,10,2,2,2,&identity)==0 && identity,
        "held_early_immutable_origin_survives_nested_pump_sideband_clear");
    if(identity && InstallActualPointerB(ctx,identity,2,4,3,0)) {
        CjguiInstalledRangeState *basis=ctx.installedRangeBasis;CjguiInternalInstalledRangeIntent intent={0};
        BOOL delivered=cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==51 &&
            cjgui_internal_renderer_claim_last_pumped_range(token,402,1,basis.candidate.bindingEpoch,
                ctx.composableSceneVersion,&intent)==0;
        CHECK(delivered && intent.rangeStart16==2 && intent.rangeLength16==2 &&
            [o.inputProxy.string isEqualToString:@"FGtJ"],"held_early_original_key_uses_later_actual_move_receipt");
        if(delivered)(void)cjgui_internal_renderer_ack_installed_range(token,&intent,1,11);
    }
    CjguiReleaseSession(token);
}

static void PointerHeldMoveTwoOriginalKeys(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_two_keys_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"y",16)];
    CHECK(moved && ctx.pendingInteractions.count==3 &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"],"held_two_keys_both_wait_after_same_move");
    if(cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){CjguiReleaseSession(token);return;}
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;CjguiInternalInstalledRangeIntent intent={0};
    BOOL first=cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token,402,1,basis.candidate.bindingEpoch,
            ctx.composableSceneVersion,&intent)==0;
    CHECK(first && intent.rangeStart16==2 && intent.rangeLength16==2 &&
        [o.inputProxy.string isEqualToString:@"FGtJ"],"held_two_keys_first_replaces_actual_move");
    if(first)CHECK(cjgui_internal_renderer_ack_installed_range(token,&intent,1,11)==0,
        "held_two_keys_first_owner_ack");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==51 &&
        [o.inputProxy.string isEqualToString:@"FGtyJ"],"held_two_keys_second_follows_first_once");
    CjguiReleaseSession(token);
}

static void PointerHeldMarkedContinuesAfterUp(id<MTLDevice> device,BOOL lateKey) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_marked_up_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    if(!lateKey)[ctx.window sendEvent:OriginalCommandKey(ctx,@"i",34)];
    CjguiOriginalCommandKey *second=lateKey ? nil : ctx.pendingInteractions.lastObject.originalCommandKey;
    CHECK(moved && (lateKey || second) && ctx.pendingInteractions.count==(lateKey ? 3 : 4) && !o.pointerCaptureActive &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"],"held_marked_up_original_MOVE_t_UP_i_order");
    if((!lateKey && !second) || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){CjguiReleaseSession(token);return;}
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)OriginalContextHandle);
    originalCallbackFault=6;
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(e.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION && o.inputProxy.hasMarkedText,
        "held_marked_up_first_key_started_original_composition");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==39,
        "held_marked_up_real_UP_dequeued_before_later_key");
    if(lateKey) {
        [ctx.window sendEvent:OriginalCommandKey(ctx,@"i",34)];
        second=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(second && second.dependency==CjguiOriginalKeyPointerMove,
            "held_marked_up_late_key_uses_live_marked_move_source");
    }
    int before=originalContextCalls;originalCallbackFault=6;
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(originalContextCalls==before+1 && second.phase==2 && o.inputProxy.hasMarkedText,
        "held_marked_up_later_key_continues_same_frozen_composition_without_END_install");
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);
    CjguiReleaseSession(token);
}

static void PointerHeldMoveDoesNotBorrowEndProof(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_wrong_END_proof_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    if(!moved || !key || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){
        CHECK(NO,"held_wrong_END_proof_setup");CjguiReleaseSession(token);return;
    }
    uint64_t identity=FreezeActualPointer(ctx,2,2,2);
    CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
    CJGuiInternalQueuedInteraction *move=p.original;
    CjguiSelectionTransferCapsule *capsule=[CjguiSelectionTransferCapsule new];
    capsule.pointerSelectionDispatch=p;
    p.original=ctx.pointerTerminalCustody.originalEnd;
    CHECK(identity && CjguiPointerDispatchPrecedesTerminal(p,ctx.pointerTerminalCustody) &&
        !CjguiPointerOriginalKeyWaitsForB(ctx,key,capsule),
        "held_move_rejects_an_otherwise_valid_legacy_END_predecessor");
    p.original=move;CjguiReleaseSession(token);
}

static BOOL PointerMarkedCommitHandle(id context,SEL selector,NSEvent *event) {
    if(originalCallbackFault==7) {
        originalCallbackFault=0;originalContextCalls++;
        CJGuiInternalSession *ctx=((CJGuiInternalWindow *)event.window).cjguiSession;
        CJGuiInternalComposableInputProxy *proxy=(id)ctx.composableSceneOverlay.inputProxy;
        CjguiCaretInputSnapshot *source=proxy.compositionSourceBefore;
        fprintf(stderr,"HELD_COMMIT_BEFORE source=%d owned=%d actual=%d choice=%llu:%llu key=%d nonce=%llu:%llu version=%lld:%lld revision=%lld sel=%lu:%lu base=%s\n",
            source!=nil,proxy.compositionSessionOwned,CjguiSourceCompositionMatchesActual(proxy),
            (unsigned long long)proxy.compositionSourceChoiceEpoch,(unsigned long long)ctx.sourceCompositionChoiceEpoch,
            ctx.window.isKeyWindow,(unsigned long long)source.candidate.nonce,(unsigned long long)ctx.selectionReceiptTransferId,
            (long long)source.acceptedVersion,(long long)ctx.selectionReceiptOwnerVersion,(long long)ctx.selectionReceiptOwnerRevision,
            (unsigned long)source.selection.location,(unsigned long)source.selection.length,
            proxy.compositionBaseString.UTF8String ?: "-");
        [ctx.composableSceneOverlay.inputHost insertText:@"天" replacementRange:NSMakeRange(NSNotFound,0)];
        return YES;
    }
    return OriginalContextHandle(context,selector,event);
}

static void VerifyWaitingPointerPresentationProjection(CJGuiInternalSession *ctx,
    CjguiPointerPresentationEpisode *episode, NSEvent *event) {
    uint64_t session = ctx.rendererSessionToken;
    CJGuiInternalQueuedInteraction *terminal = episode.presentationTerminal;
    CjguiInternalRendererEvent ignored = {0};
    (void)cjgui_internal_renderer_pump_event(session,0,&ignored);
    CJGuiInternalQueuedInteraction *head = ctx.pendingInteractions.firstObject;
    CHECK(head.originalCommandKey.event == event && !head.originalCommandKey.completedB,
        "presentation_projection_exact_original_key_waiting");
    if(head.originalCommandKey.event != event) return;

    // The fixture controls the resource proof tag. The signed window tests
    // separately exercise native preparation, the frame, and actual restore.
    uint64_t base = ctx.composableSceneVersion;
    uint64_t oldTarget = ctx.stagedComposableSceneVersion;
    CjguiPreparedFrameResourceProof *oldProof = ctx.stagedFrameResourceProof;
    CjguiPreparedFrameResourceProof *proof = [CjguiPreparedFrameResourceProof new];
    proof.view = ctx.view; proof.sessionToken = session; proof.sessionGeneration = ctx.sessionGeneration;
    proof.preparationId = 201; proof.sceneVersion = base + 1;
    ctx.stagedFrameResourceProof = proof; ctx.stagedComposableSceneVersion = proof.sceneVersion;
    CjguiInternalRendererStatus (^stage)(uint64_t,uint64_t,int64_t) =
        ^CjguiInternalRendererStatus(uint64_t prep, uint64_t terminalScene, int64_t focus) {
            return cjgui_internal_renderer_stage_pointer_presentation_projection(session,episode.presentationWindow,
                terminal.compositionId,terminal.bindingEpoch,terminal.nodeId,terminal.resourceId,terminal.nodeKind,
                1,1,4,11,3,4,3,focus,terminalScene,prep,base,base+1);
        };
    CHECK(stage(202,terminal.projectionVersion,3)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
        stage(201,terminal.projectionVersion+1,3)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
        stage(201,terminal.projectionVersion,4)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
        CjguiPresentInputDispositionForProjectionOnMain(ctx,nil,proof)==CjguiPresentDispatchOriginalA,
        "presentation_projection_wrong_preparation_terminal_or_choice_will_not_publish");
    CHECK(stage(201,terminal.projectionVersion,3)==CJGUI_INTERNAL_RENDERER_OK &&
        CjguiPresentInputDispositionForProjectionOnMain(ctx,nil,proof)==CjguiPresentSuccessorWaitingThisB &&
        CjguiPresentInputDispositionOnMain(ctx,nil)==CjguiPresentDispatchOriginalA,
        "presentation_projection_only_tagged_prepared_scene_can_pass");
    uint64_t previousMenuScene = ctx.stagedComposableCommandMenuVersion;
    ctx.stagedComposableCommandMenuVersion = base;
    CHECK(CjguiCommitComposableCommandMenuWithInstallationOnMain(session,nil)==CJGUI_INTERNAL_RENDERER_OK &&
        !head.originalCommandKey.refusalReason && !head.originalCommandKey.completedB &&
        ctx.pendingInteractions.firstObject==head,
        "presentation_projection_menu_publication_keeps_unresolved_text_key_waiting");
    ctx.stagedComposableCommandMenuVersion = previousMenuScene;

    NSUInteger index = CjguiOwnerPumpTicketIndex(session);
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiOwnerPumpTicket previous = gCjguiOwnerPumpTickets[index];
    gCjguiOwnerPumpTickets[index].session = session;
    gCjguiOwnerPumpTickets[index].sessionGeneration = ctx.sessionGeneration;
    gCjguiOwnerPumpTickets[index].state = CjguiOwnerPumpTicketReady;
    gCjguiOwnerPumpTickets[index].event.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    CHECK(CjguiPresentInputDispositionForProjectionOnMain(ctx,nil,proof)==CjguiPresentDispatchOriginalA,
        "presentation_projection_ready_independent_event_precedes_prepared_scene");
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    gCjguiOwnerPumpTickets[index] = previous;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);

    ctx.composableScenePublishInProgress = YES; ctx.composableSceneVersion = proof.sceneVersion;
    ctx.stagedFrameResourceProof = nil;
    CHECK(CjguiPresentInputDispositionForProjectionOnMain(ctx,nil,proof)==CjguiPresentSuccessorWaitingThisB &&
        CjguiPresentInputDispositionForProjectionOnMain(ctx,nil,nil)==CjguiPresentDispatchOriginalA &&
        !CjguiMaterializeOriginalCommandKeyAtHead(ctx) && ctx.pendingInteractions.firstObject==head &&
        head.originalCommandKey.event==event && head.originalCommandKey.phase==0,
        "presentation_projection_same_proof_at_frame_does_not_release_original_key");
    ctx.composableScenePublishInProgress = NO; ctx.composableSceneVersion = base;
    ctx.stagedFrameResourceProof = oldProof; ctx.stagedComposableSceneVersion = oldTarget;
}

static void PointerHeldMarkedContinuesAfterLaterMove(id<MTLDevice> device,BOOL manualCancel,BOOL samePoint) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_marked_move_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    moved=moved && CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(samePoint ? 40 : 60,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"i",34)];
    CjguiOriginalCommandKey *second=ctx.pendingInteractions.lastObject.originalCommandKey;
    CHECK(moved && second && ctx.pendingInteractions.count==4 && o.pointerCaptureActive,
        "held_marked_move_original_MOVE_t_MOVE_i_order");
    if(!moved || !second || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){CjguiReleaseSession(token);return;}
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)PointerMarkedCommitHandle);
    originalCallbackFault=6;(void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(e.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION && o.inputProxy.hasMarkedText,
        "held_marked_move_first_key_started_original_composition");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==38,
        "held_marked_move_later_MOVE_dequeued_before_later_key");
    CJGuiInternalQueuedInteraction *later=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin origin={.generation=later.pointerStreamSessionGeneration,
        .gesture=later.pointerStreamBindingEpoch,.first=later.pointerStreamFirstSequence,.last=later.pointerStreamLastSequence,
        .previous=later.pointerStreamPreviousSequence,.coordinate=later.coordinateEpoch,.scene=later.projectionVersion,
        .nodeId=later.nodeId,.resourceId=later.resourceId,.nodeKind=later.nodeKind,.phase=later.pointerStreamPhase};
    CHECK(cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin)==0 &&
        o.pointerCaptureActive && o.inputProxy.hasMarkedText && !second.refusalReason,
        "held_marked_move_later_refusal_preserves_live_marked_cohort");
    int before=originalContextCalls;originalCallbackFault=6;
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(originalContextCalls==before+1 && second.phase==2 && o.inputProxy.hasMarkedText,
        "held_marked_move_later_key_continues_same_frozen_composition");
    [ctx.window sendEvent:OriginalCommandKey(ctx,@" ",49)];
    originalCallbackFault=7;(void)cjgui_internal_renderer_pump_event(token,0,&e);
    CJGuiInternalQueuedInteraction *terminal = ctx.pendingInteractions.firstObject;
    CHECK(e.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
        terminal == ctx.pointerPresentationEpisode.presentationTerminal &&
        e.nodeId == terminal.nodeId && e.resourceId == terminal.resourceId &&
        e.selectionStart == terminal.selectionStart && e.selectionEnd == terminal.selectionEnd,
        "held_presentation_selection_callback_precedes_terminal_and_later_original_key");
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    fprintf(stderr,"HELD_COMMIT_DIAGNOSTIC kind=%u marked=%d body=%s source_commit=%d pending=%lu disposition=%u\n",
        e.kind,o.inputProxy.hasMarkedText,o.inputProxy.string.UTF8String,ctx.sourceCompositionContinuation.valid,
        (unsigned long)ctx.pendingInteractions.count,ctx.pointerTerminalCustody.lastMoveDisposition);
    for(CJGuiInternalQueuedInteraction *item in ctx.pendingInteractions)
        fprintf(stderr,"HELD_COMMIT_QUEUE kind=%u dep=%u key=%s\n",item.kind,item.originalCommandKey.dependency,
            item.originalCommandKey.event.characters.UTF8String ?: "-");
    CHECK(e.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION &&
        !o.inputProxy.hasMarkedText && [o.inputProxy.string isEqualToString:@"FG天J"] &&
        !ctx.sourceCompositionContinuation,
        "held_marked_visual_text_commit_has_no_multiline_source_handoff");
    // Experimental control only: manual CANCEL never counts as the automatic
    // recovery case or as proof of owner commit and persistence.
    if(manualCancel)[o endPointerCaptureAtPoint:NSMakePoint(o.pointerCaptureX,o.pointerCaptureY) cancelled:YES];
    NSEvent *follow=OriginalCommandKey(ctx,@"y",16);
    int held=0;
    if(manualCancel) {
        [ctx.window sendEvent:follow];
    } else {
        // Mirror the window's first admission step, keeping this precise event
        // available for inspection and never dispatching it twice.
        held=CjguiRetainOriginalCommandKey(ctx,follow,NO);
        if(!held)[ctx.window sendEvent:follow];
        BOOL found=NO;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            if(q.originalCommandKey.event==follow)found=YES;
            fprintf(stderr,"HELD_FOLLOW_ITEM kind=%u event_match=%d dependency=%u refusal=%s\n",
                q.kind,q.originalCommandKey.event==follow,q.originalCommandKey.dependency,
                q.originalCommandKey.refusalReason.UTF8String ?: "-");
        }
        fprintf(stderr,"HELD_FOLLOW_ADMISSION held=%d same_event_queued=%d\n",held,found);
        CHECK(held>0 && found,"held_marked_visual_next_original_y_retained_until_owner_receipt");
        CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
        CjguiCancelRefusedMoveCapture(ctx,t);
        CHECK(o.pointerCaptureActive && ctx.pendingInteractions.lastObject.originalCommandKey.event==follow &&
            !ctx.pendingInteractions.lastObject.originalCommandKey.refusalReason,
            "held_presentation_failed_move_cleanup_cannot_retire_waiting_original_y");
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        CJGuiInternalQueuedInteraction *terminal=episode.presentationTerminal;
        uint64_t win=episode.presentationWindow,comp=terminal.compositionId,binding=terminal.bindingEpoch;
        CHECK(terminal && cjgui_internal_renderer_accept_pointer_presentation_commit(token,win,comp,binding,
            terminal.nodeId,terminal.resourceId,terminal.nodeKind,1,1,4,11,3,4,3,3)==0,
            "held_presentation_accepts_only_its_actual_terminal_and_decision");
        VerifyWaitingPointerPresentationProjection(ctx,episode,follow);
        CHECK(cjgui_internal_renderer_accept_pointer_presentation_commit(token,win,comp,binding,
            terminal.nodeId,terminal.resourceId,terminal.nodeKind,1,2,4,11,3,4,3,3)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            cjgui_internal_renderer_refuse_pointer_presentation_commit(token,win,comp,binding,
            terminal.nodeId+1,terminal.resourceId,terminal.nodeKind)==CJGUI_INTERNAL_RENDERER_SCENE_STALE,
            "held_presentation_wrong_ticket_or_terminal_cannot_settle_original");
        CHECK(cjgui_internal_renderer_complete_pointer_presentation_commit(token,win,comp,binding,
            terminal.nodeId,terminal.resourceId,terminal.nodeKind,1,1,4,11,3,4,3,3,
            &lastActualPointerReceipt,4)==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            !episode.presentationReady && !ctx.pendingInteractions.lastObject.originalCommandKey.refusalReason &&
            ctx.pendingInteractions.lastObject.originalCommandKey.event==follow,
            "held_presentation_old_actual_receipt_cannot_release_original");
        CjguiOriginalCommandKey *originalY=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(cjgui_internal_renderer_refuse_pointer_presentation_commit(token,win,comp,binding,
            terminal.nodeId,terminal.resourceId,terminal.nodeKind)==0 && originalY.refusalReason &&
            [o.inputProxy.string isEqualToString:@"FG天J"],
            "held_presentation_exact_refusal_settles_only_its_waiting_y_without_edit");
        (void)cjgui_internal_renderer_pump_event(token,0,&e);
        (void)cjgui_internal_renderer_pump_event(token,0,&e);
        CHECK(originalY.phase==2 && [o.inputProxy.string isEqualToString:@"FG天J"],
            "held_presentation_refused_original_retires_without_interpretation");
    }
    CjguiOriginalCommandKey *afterCommit=ctx.pendingInteractions.lastObject.originalCommandKey;
    fprintf(stderr,"HELD_FOLLOW_DIAGNOSTIC key=%s dep=%u refusal=%s source_match=%d body=%s pending=%lu\n",
        afterCommit.event.characters.UTF8String ?: "-",afterCommit.dependency,afterCommit.refusalReason.UTF8String ?: "-",
        afterCommit.sourceCompositionCommit==ctx.sourceCompositionContinuation,o.inputProxy.string.UTF8String,
        (unsigned long)ctx.pendingInteractions.count);
    if(manualCancel)CHECK([o.inputProxy.string isEqualToString:@"FG天yJ"],
        "held_marked_visual_manual_cancel_next_key_reaches_proxy_control");
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);
    CjguiReleaseSession(token);
}

// Controlled owner decision/terminal, but the installed receipt and pointer
// CANCEL below come from their real native producers. This is not a managed
// presentation mapper or a real IME commit test.
static void PointerPresentationActualReceiptControl(id<MTLDevice> device,int mode) {
    BOOL late=mode==1, nextMarked=mode==2;
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"presentation_receipt_control_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    if(!moved || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38) {
        CHECK(NO,"presentation_receipt_control_move");CjguiReleaseSession(token);return;
    }
    CJGuiInternalQueuedInteraction *move=ctx.pumpedPointerInteraction;
    t.markedMove=move;t.markedMoveSequence=move.pointerStreamLastSequence;
    CjguiInternalPointerSelectionOrigin origin={.generation=move.pointerStreamSessionGeneration,
        .gesture=move.pointerStreamBindingEpoch,.first=move.pointerStreamFirstSequence,.last=move.pointerStreamLastSequence,
        .previous=move.pointerStreamPreviousSequence,.coordinate=move.coordinateEpoch,.scene=move.projectionVersion,
        .nodeId=move.nodeId,.resourceId=move.resourceId,.nodeKind=move.nodeKind,.phase=move.pointerStreamPhase};
    CJGuiInternalQueuedInteraction *terminal=CjguiEnqueueCompositionPhase(ctx,
        CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT,1,@"",NSMakeRange(2,0),2,0,-1,0,77,
        ctx.ownedTextSessionBindingEpoch);
    CjguiPointerPresentationEpisode *episode=[CjguiPointerPresentationEpisode new];
    episode.pointer=t;episode.presentationTerminal=terminal;
    episode.presentationWindow=ctx.installedRangeBasis.candidate.windowInstanceToken;ctx.pointerPresentationEpisode=episode;
    uint64_t win=episode.presentationWindow, binding=terminal.bindingEpoch, node=terminal.nodeId;
    int64_t resource=terminal.resourceId;uint32_t kind=terminal.nodeKind;
    BOOL refused=cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin)==0;
    CHECK(refused && o.pointerCaptureActive,"presentation_control_real_move_refusal_waits_for_actual_receipt");
    NSEvent *y=OriginalCommandKey(ctx,@"y",16);CjguiOriginalCommandKey *originalY=nil;
    if(!late) {
        int held=CjguiRetainOriginalCommandKey(ctx,y,NO);originalY=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(held==1 && originalY.event==y,"presentation_control_early_exact_original_y_retained");
        for(int which=0;which<2;which++) {
            NSString *text=which ? @"w" : @"s";
            NSEvent *shortcut=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
                windowNumber:ctx.window.windowNumber context:nil characters:text charactersIgnoringModifiers:text
                isARepeat:NO keyCode:which ? 13 : 1];
            CHECK(CjguiRetainOriginalCommandKey(ctx,shortcut,NO)==0 && !originalY.refusalReason,
                "presentation_control_independent_cmd_s_w_follow_normal_window_path");
        }
    }
    CjguiOriginalCommandKey *nextKey=nil;
    if(nextMarked) {
        NSEvent *i=OriginalCommandKey(ctx,@"i",34);
        int held=CjguiRetainOriginalCommandKey(ctx,i,NO);nextKey=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(held==1 && nextKey.event==i,"presentation_control_next_composition_second_key_queued");
    }
    int accept=cjgui_internal_renderer_accept_pointer_presentation_commit(token,win,77,binding,node,resource,kind,
        1,1,4,10,2,2,2,2);
    if(mode==3) {
        CHECK(cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(token,origin.gesture)==0 &&
            !ctx.pointerTerminalCustody && ctx.pointerPresentationEpisode==episode &&
            originalY.phase==0 && !originalY.refusalReason,
            "presentation_control_owner_epoch_cancel_retires_only_old_pointer");
    }
    if(mode==4) {
        CjguiCancelOriginalCommandKeys(ctx,nil,"controlled_global_cancel");
        CHECK(!ctx.pointerPresentationEpisode && originalY.refusalReason,
            "presentation_control_global_cancel_retires_episode_and_waiter");
        CjguiReleaseSession(token);return;
    }
    int complete=accept==0 ? cjgui_internal_renderer_complete_pointer_presentation_commit(token,win,77,binding,
        node,resource,kind,1,1,4,10,2,2,2,2,&lastActualPointerReceipt,2) : -1;
    fprintf(stderr,"PRESENTATION_RECEIPT_CONTROL late=%d accept=%d complete=%d active=%d queue=%lu\n",
        late,accept,complete,o.pointerCaptureActive,(unsigned long)ctx.pendingInteractions.count);
    BOOL actualCancel=NO;
    NSUInteger queueIndex=0;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        fprintf(stderr,"PRESENTATION_CONTROL_QUEUE late=%d index=%lu kind=%u event_match=%d gesture=%llu mono_ns=%llu\n",
            late,(unsigned long)queueIndex++,q.kind,q.originalCommandKey.event==y,
            (unsigned long long)q.pointerStreamBindingEpoch,(unsigned long long)CjguiOwnerTraceNanoseconds());
        if(q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL &&
            q.pointerStreamBindingEpoch==origin.gesture)actualCancel=YES;
    }
    if(mode!=3)CHECK(accept==0 && complete==0 && !o.pointerCaptureActive && actualCancel,
        "presentation_control_actual_receipt_enqueues_exact_old_gesture_cancel");
    else CHECK(accept==0 && complete==0 && !o.pointerCaptureActive && !originalY.refusalReason,
        "presentation_control_receipt_after_owner_epoch_cancel_preserves_y");
    CHECK(cjgui_internal_renderer_complete_pointer_presentation_commit(token,win,77,binding,
        node,resource,kind,1,1,4,10,2,2,2,2,&lastActualPointerReceipt,2)==0,
        "presentation_control_duplicate_exact_receipt_is_idempotent");
    if(late) {
        int held=CjguiRetainOriginalCommandKey(ctx,y,NO);originalY=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(held==1 && originalY.event==y,"presentation_control_late_exact_original_y_retained");
    } else {
        BOOL found=NO;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)if(q.originalCommandKey==originalY)found=YES;
        CHECK(originalY.phase==0 && !originalY.refusalReason && found,
            mode==3 ? "presentation_control_owner_epoch_cancel_keeps_y_in_fifo" :
                "presentation_control_actual_cancel_preserves_early_y");
    }
    Method method=nil;
    if(nextMarked) {
        method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
        originalContextHandleIMP=method_setImplementation(method,(IMP)PointerMarkedCommitHandle);
        originalCallbackFault=6;
    }
    for(int i=0;i<6 && originalY.phase==0;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
    if(nextMarked) {
        CHECK(originalY.phase==2 && o.inputProxy.hasMarkedText && !originalY.refusalReason,
            "presentation_control_first_next_key_starts_new_marked_run");
        int callsBefore=originalContextCalls;originalCallbackFault=6;
        for(int i=0;i<6 && nextKey.phase==0;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
        CHECK(nextKey.phase==2 && originalCallbackFault==0 && originalContextCalls==callsBefore+1 && o.inputProxy.hasMarkedText,
            "presentation_control_queued_second_key_continues_new_marked_run");
        [ctx.window sendEvent:OriginalCommandKey(ctx,@" ",49)];
        NSEvent *laterKey=OriginalCommandKey(ctx,@"u",32);[ctx.window sendEvent:laterKey];
        CjguiOriginalCommandKey *later=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(later.event==laterKey && later.presentationEpisode==episode,
            "presentation_control_next_terminal_later_original_is_queued_on_old_prefix");
        originalCallbackFault=7;
        for(int i=0;i<6 && o.inputProxy.hasMarkedText;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
        CjguiPointerPresentationEpisode *next=ctx.pointerPresentationEpisode;
        CHECK(next && next!=episode && next.presentationTerminal.compositionId!=77 &&
            !next.presentationAccepted && !next.presentationReady,
            "presentation_control_new_terminal_has_new_unsettled_decision");
        CHECK(later.event==laterKey && later.presentationEpisode==next &&
            later.presentationPredecessor==next.presentationTerminal && !later.completedB && !later.refusalReason &&
            cjgui_internal_renderer_complete_pointer_presentation_commit(token,win,77,binding,
                node,resource,kind,1,1,4,10,2,2,2,2,&lastActualPointerReceipt,2)==CJGUI_INTERNAL_RENDERER_SCENE_STALE,
            "presentation_control_old_receipt_cannot_release_new_episode_later_key");
        originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);
        CjguiReleaseSession(token);return;
    }
    CHECK(originalY.phase==2 && !originalY.refusalReason && [o.inputProxy.string isEqualToString:@"FGyHIJ"],
        late ? "presentation_control_late_y_interpreted_once_on_actual_receipt" :
            "presentation_control_early_y_interpreted_once_on_actual_receipt");
    CHECK(!ctx.pointerPresentationEpisode,
        "presentation_control_retired_terminal_has_no_old_decision_for_next_composition");
    CjguiReleaseSession(token);
}

static void PointerHeldPlainAfterUpWaitsForEnd(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_plain_up_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"i",34)];
    CjguiOriginalCommandKey *second=ctx.pendingInteractions.lastObject.originalCommandKey;
    CHECK(moved && second && second.dependency==CjguiOriginalKeyPointerEnd,
        "held_plain_up_later_independent_key_is_END_dependent");
    if(!second || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){CjguiReleaseSession(token);return;}
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;CjguiInternalInstalledRangeIntent intent={0};
    BOOL first=cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token,402,1,basis.candidate.bindingEpoch,
            ctx.composableSceneVersion,&intent)==0;
    CHECK(first && [o.inputProxy.string isEqualToString:@"FGtJ"] && !o.inputProxy.hasMarkedText,
        "held_plain_up_first_key_did_not_start_composition");
    if(first)(void)cjgui_internal_renderer_ack_installed_range(token,&intent,1,11);
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==39 &&
        second.dependency==CjguiOriginalKeyPointerEnd && !second.completedB,
        "held_plain_up_real_END_precedes_unresolved_independent_key");
    CHECK(cjgui_internal_renderer_pump_event(token,0,&e)==0 && !e.kind && second.phase==0 &&
        [o.inputProxy.string isEqualToString:@"FGtJ"],"held_plain_up_key_never_borrows_move_source");
    CjguiReleaseSession(token);
}

static void PointerHeldMoveNewGestureRefusesOldKey(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_new_gesture_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    uint64_t gesture=o.pointerCaptureGestureEpoch;
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],NSMakePoint(40,150),gesture);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    CjguiOriginalCommandKey *old=ctx.pendingInteractions.lastObject.originalCommandKey;
    [o cancelPointerCapture];
    BOOL newCapture=[o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(50,150)];
    CHECK(moved && old && old.refusalReason && newCapture && o.pointerCaptureGestureEpoch!=gesture &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "held_new_gesture_ends_only_old_original_without_write");
    CjguiReleaseSession(token);
}

static void PointerHeldMoveRetiresQueuedOldBranch(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"held_old_branch_actual_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    if(!moved || !key || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){
        CHECK(NO,"held_old_branch_real_move");CjguiReleaseSession(token);return;
    }
    uint64_t update=FreezeActualPointer(ctx,2,2,2);moveOldBranchWasRetired=NO;injectMoveOldBranchQueue=YES;
    BOOL installed=update && InstallActualPointerB(ctx,update,2,4,3,0);
    injectMoveOldBranchQueue=NO;
    CHECK(installed && moveOldBranchWasRetired && key.completedB && !key.refusalReason,
        "held_old_branch_removed_before_reenumerating_live_originals");
    CjguiReleaseSession(token);
}

static void PointerMarkedSurvivesEndRefusal(id<MTLDevice> device,BOOL exact) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"end_probe_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"t",17)];
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    NSEvent *i=OriginalCommandKey(ctx,@"i",34);[ctx.window sendEvent:i];
    CjguiOriginalCommandKey *second=ctx.pendingInteractions.lastObject.originalCommandKey;
    if(!moved || !second || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38) {
        CHECK(NO,"end_probe_move");CjguiReleaseSession(token);return;
    }
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)OriginalContextHandle);
    originalCallbackFault=6;(void)cjgui_internal_renderer_pump_event(token,0,&e);
    BOOL marked=e.kind==52 && o.inputProxy.hasMarkedText;
    int beforeDep=second.dependency;BOOL beforeReady=second.completedB!=nil;
    int endPump=cjgui_internal_renderer_pump_event(token,0,&e);
    uint64_t identity=0;
    int freezeStatus=exact ? FreezeActualPointerStatus(ctx,3,2,4,&identity) : 0;
    int status=cjgui_internal_renderer_refuse_pointer_selection_dispatch(token,exact ? identity : 0);
    fprintf(stderr,"END_DISPATCH_IDENTITY exact=%d freeze_status=%d identity=%llu\n",exact,freezeStatus,(unsigned long long)identity);
    NSString *reason=second.refusalReason;int calls=originalContextCalls;originalCallbackFault=6;
    (void)cjgui_internal_renderer_pump_event(token,0,&e);
    fprintf(stderr,"END_OBSERVATION marked=%d dep_before=%d completedB=%d end_pump=%d refuse_status=%d refusal=%s phase=%u context_called=%d event_match=%d\n",
        marked,beforeDep,beforeReady,endPump,status,reason.UTF8String ?: "-",second.phase,
        originalContextCalls-calls,second.event==i);
    CHECK(marked && beforeDep==CjguiOriginalKeyPointerMove && beforeReady && endPump==0 && status==0 && second.event==i,
        "end_real_move_marked_cohort_and_exact_end_refusal_reached");
    CHECK(!reason && originalContextCalls==calls+1 && originalCallbackFault==0,
        "held_marked_exact_end_refusal_preserves_same_original_i");
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);
    CjguiReleaseSession(token);
}


// A later real drag sample aborts a PREPARING selection before publication.
// The rejected sample is not a physical cancellation of the gesture.
static void PointerMovePublishAbortContinuesGesture(id<MTLDevice> device,int mode) {
    BOOL trueCancel=mode==1,noIdentity=mode==2;
    BOOL projectedCorrection=mode==3,changedSource=mode==4;
    BOOL pointerOnly=projectedCorrection || changedSource;
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"move_abort_real_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    uint64_t gesture=o.pointerCaptureGestureEpoch;
    BOOL moved=[o updatePointerCaptureAtPoint:NSMakePoint(35,150)];
    if(!moved || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){
        CHECK(NO,"move_abort_first_actual_dispatch");CjguiReleaseSession(token);return;
    }
    uint64_t first=FreezeActualPointer(ctx,2,2,2),transfer=0;
    CJGuiInternalQueuedInteraction *firstMove=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin firstOrigin={.generation=firstMove.pointerStreamSessionGeneration,
        .gesture=firstMove.pointerStreamBindingEpoch,.first=firstMove.pointerStreamFirstSequence,
        .last=firstMove.pointerStreamLastSequence,.previous=firstMove.pointerStreamPreviousSequence,
        .coordinate=firstMove.coordinateEpoch,.scene=firstMove.projectionVersion,.nodeId=firstMove.nodeId,
        .resourceId=firstMove.resourceId,.nodeKind=firstMove.nodeKind,.phase=firstMove.pointerStreamPhase};
    BOOL created=first && cjgui_internal_renderer_selection_transfer_create(token,&transfer)==0;
    NSData *body=[o.nodes[1].value dataUsingEncoding:NSUTF8StringEncoding];uint8_t bytes[65536]={0};
    CjguiInternalSelectionTransferCandidate candidate=CaptureCandidateForTarget(ctx,transfer,
        ctx.composableSceneVersion,0,body);
    int captured=created ? cjgui_internal_renderer_selection_transfer_capture_current(token,&candidate,bytes,sizeof(bytes)) : -1;
    if(captured!=0){CHECK(NO,"move_abort_selection_capture");CjguiReleaseSession(token);return;}
    if(pointerOnly && cjgui_internal_renderer_bind_pointer_selection_dispatch(token,first,transfer)!=0) {
        CHECK(NO,"move_abort_selection_dispatch_bound");CjguiReleaseSession(token);return;
    }
    NSEvent *t=pointerOnly ? nil : OriginalCommandKey(ctx,@"t",17);
    if(t)[ctx.window sendEvent:t];
    CjguiOriginalCommandKey *old=ctx.pendingInteractions.lastObject.originalCommandKey;
    NSPoint windowPoint=[o convertPoint:NSMakePoint(60,150) toView:nil];
    NSEvent *drag=[NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:windowPoint modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber context:nil
        eventNumber:0 clickCount:1 pressure:1.0];
    [o mouseDragged:drag];
    uint32_t state=0,refs=0;uint8_t cancelled=0;
    int observed=cjgui_internal_renderer_selection_transfer_state(token,transfer,&state,&cancelled,&refs);
    int publish=cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer);
    BOOL later=ctx.pointerTerminalCustody.lastMove &&
        ctx.pointerTerminalCustody.lastMove!=ctx.pointerSelectionDispatch.original &&
        ctx.pointerTerminalCustody.lastMove.pointerStreamBindingEpoch==gesture;
    fprintf(stderr,"MOVE_ABORT_OBSERVATION capture=%d state_status=%d state=%u cancelled=%u publish=%d later=%d queue=%lu\n",
        o.pointerCaptureActive,observed,state,cancelled,publish,later,(unsigned long)ctx.pendingInteractions.count);
    CHECK((pointerOnly ? !old : old.event==t) && observed==0 && state==CJGUI_SELECTION_TRANSFER_ABORTED && publish==33 && later,
        "move_abort_real_later_drag_aborts_only_preparing_transfer");
    CjguiPointerTerminalCustody *custody=ctx.pointerTerminalCustody;
    CjguiPointerSelectionDispatchProof *proof=ctx.pointerSelectionDispatch;
    CJGuiInternalQueuedInteraction *newer=custody.lastMove;
    CHECK(CjguiRefusedMoveHasProvenLiveSuccessor(ctx,custody,proof.original,proof.source),
        "move_abort_live_successor_identity_and_actual_source_proven");
    uint64_t savedGesture=newer.pointerStreamBindingEpoch;newer.pointerStreamBindingEpoch++;
    CHECK(!CjguiRefusedMoveHasProvenLiveSuccessor(ctx,custody,proof.original,proof.source),
        "move_abort_other_gesture_cannot_preserve_capture");newer.pointerStreamBindingEpoch=savedGesture;
    uint64_t savedCoordinate=newer.coordinateEpoch;newer.coordinateEpoch++;
    CHECK(!CjguiRefusedMoveHasProvenLiveSuccessor(ctx,custody,proof.original,proof.source),
        "move_abort_wrong_coordinate_cannot_preserve_capture");newer.coordinateEpoch=savedCoordinate;
    uint64_t savedPrevious=newer.pointerStreamPreviousSequence;newer.pointerStreamPreviousSequence++;
    CHECK(!CjguiRefusedMoveHasProvenLiveSuccessor(ctx,custody,proof.original,proof.source),
        "move_abort_wrong_sequence_cannot_preserve_capture");newer.pointerStreamPreviousSequence=savedPrevious;
    uint64_t savedBinding=ctx.ownedTextSessionBindingEpoch;ctx.ownedTextSessionBindingEpoch++;
    CHECK(!CjguiRefusedMoveHasProvenLiveSuccessor(ctx,custody,proof.original,proof.source),
        "move_abort_changed_actual_source_cannot_preserve_capture");ctx.ownedTextSessionBindingEpoch=savedBinding;
    if(pointerOnly) {
        uint64_t revision=o.installedRangeSelectionRevision;
        o.applyingProjection=YES;
        if(projectedCorrection) {
            [o.inputProxy setSelectedRange:NSMakeRange(2,1)
                affinity:NSSelectionAffinityDownstream stillSelecting:NO];
        } else {
            o.inputProxy.string=@"FGXIJ";
        }
        o.applyingProjection=NO;
        CHECK(o.installedRangeSelectionRevision==revision && ctx.pendingInteractions.count==1 &&
            CjguiCaretSnapshotAuthorityMatchesActual(ctx,proof.source) &&
            !CjguiCaretSnapshotMatchesActual(ctx,proof.source),
            "move_abort_projection_changes_range_or_bytes_without_changing_source_identity");
    }
    int replay=cjgui_internal_renderer_selection_transfer_replay_input(token,transfer);
    int release=cjgui_internal_renderer_selection_transfer_release(token,transfer);
    CHECK(replay==0 && release==0,"move_abort_owner_retires_aborted_transfer_before_next_install");
    if(trueCancel)[o endPointerCaptureAtPoint:NSMakePoint(60,150) cancelled:YES];
    int refusal;
    if(noIdentity) {
        CjguiRetirePointerDispatchCharge(ctx,ctx.pointerSelectionDispatch);ctx.pointerSelectionDispatch=nil;
        refusal=cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&firstOrigin);
    } else refusal=cjgui_internal_renderer_refuse_pointer_selection_dispatch(token,first);
    if(changedSource) {
        CHECK(refusal==0 && !o.pointerCaptureActive && ctx.pendingInteractions.count==2 &&
            ctx.pendingInteractions.firstObject==newer &&
            ctx.pendingInteractions.lastObject.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL,
            "move_abort_changed_source_bytes_cancel_instead_of_preserving_capture");
        CjguiReleaseSession(token);return;
    }
    if(trueCancel) {
        CHECK(!o.pointerCaptureActive && !ctx.pointerTerminalCustody,
            "move_abort_true_cancel_never_resurrects_gesture");
        CjguiReleaseSession(token);return;
    }
    CHECK(refusal==0 && (pointerOnly ? !old : old.refusalReason!=nil) && o.pointerCaptureActive && o.pointerCaptureGestureEpoch==gesture,
        "move_abort_refuses_exact_old_key_but_keeps_proven_live_later_drag");
    if(!o.pointerCaptureActive){CjguiReleaseSession(token);return;}
    NSEvent *y=OriginalCommandKey(ctx,@"y",16);[ctx.window sendEvent:y];
    CjguiOriginalCommandKey *next=ctx.pendingInteractions.lastObject.originalCommandKey;
    if(projectedCorrection) {
        CHECK(next.event==y && next.pointerPredecessor==newer && next.phase==0 && !next.completedB &&
            [o.inputProxy.string isEqualToString:@"FGHIJ"],
            "move_abort_preserved_drag_does_not_authorize_key_before_its_own_actual_B");
    }
    for(int i=0;i<4 && (!ctx.pumpedPointerInteraction || ctx.pumpedPointerInteraction==firstMove);i++)
        (void)cjgui_internal_renderer_pump_event(token,0,&e);
    BOOL target=e.kind==38 && ctx.pumpedPointerInteraction.pointerStreamBindingEpoch==gesture;
    uint64_t second=target ? FreezeActualPointer(ctx,2,2,2) : 0;
    BOOL installed=second && InstallActualPointerB(ctx,second,2,4,3,0);
    for(int i=0;i<4 && next.phase==0;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
    CHECK(installed && next.event==y && next.phase==2 && !next.refusalReason &&
        [o.inputProxy.string isEqualToString:@"FGyJ"],
        "move_abort_new_actual_move_selection_owns_following_original_key_once");
    CjguiReleaseSession(token);
}

static void PointerEndRefusalStillSettlesDependentKey(id<MTLDevice> device,BOOL exact) {
    CjguiInternalSelectionTransferReceipt r={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&r);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInternalRendererEvent e={0};uint64_t token=ctx.rendererSessionToken;
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    if(!started){CHECK(NO,"end_refusal_dependent_begin");CjguiReleaseSession(token);return;}
    uint64_t begin=FreezeActualPointer(ctx,1,1,4);
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CjguiReleaseSession(token);return;}
    BOOL moved=[o updatePointerCaptureAtPoint:NSMakePoint(40,150)];
    [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:NO];
    NSEvent *t=OriginalCommandKey(ctx,@"t",17);[ctx.window sendEvent:t];
    CjguiOriginalCommandKey *key=ctx.pendingInteractions.lastObject.originalCommandKey;
    if(!moved || !key || key.dependency!=CjguiOriginalKeyPointerEnd ||
        cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){
        CHECK(NO,"end_refusal_dependent_move");CjguiReleaseSession(token);return;
    }
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0) ||
        cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=39){
        CHECK(NO,"end_refusal_dependent_actual_up");CjguiReleaseSession(token);return;
    }
    uint64_t identity=0;int frozen=exact ? FreezeActualPointerStatus(ctx,3,2,4,&identity) : 0;
    int status=cjgui_internal_renderer_refuse_pointer_selection_dispatch(token,exact ? identity : 0);
    CHECK(frozen==0 && status==0 && key.event==t && key.refusalReason &&
        [o.inputProxy.string isEqualToString:@"FGHIJ"],
        "end_refusal_still_rejects_its_own_unmarked_dependent_key");
    CjguiReleaseSession(token);
}

// An already-installed MOVE allows t to enter the real AppKit context directly.
// Its owned preedit must survive only a later identical-position MOVE.
static BOOL DirectMarkedContextHandle(id context,SEL selector,NSEvent *event) {
    if(event.type==NSEventTypeKeyUp) {originalContextCalls++;originalKeyUpContextCalls++;return YES;}
    originalCallbackFault=6;return OriginalContextHandle(context,selector,event);
}
static void PointerInstalledMoveDirectMarkedLaterMove(id<MTLDevice> device, int mode) {
    BOOL differentPoint=mode==1,missingReceipt=mode==2,afterRefusal=mode==3;
    CjguiInternalSelectionTransferReceipt receipt={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&receipt);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t token=ctx.rendererSessionToken;CjguiInternalRendererEvent e={0};
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    uint64_t begin=started ? FreezeActualPointer(ctx,1,1,4) : 0;
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)) {CHECK(NO,"direct_marked_setup_begin");CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    if(!moved || cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38) {CHECK(NO,"direct_marked_setup_move");CjguiReleaseSession(token);return;}
    uint64_t first=FreezeActualPointer(ctx,2,2,2);
    if(!first || !InstallActualPointerB(ctx,first,2,4,3,0)) {CHECK(NO,"direct_marked_setup_install");CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)DirectMarkedContextHandle);
    if(missingReceipt)ctx.selectionReceiptPointerDispatch=nil;
    int before=originalContextCalls;originalCallbackFault=6;
    CjguiPointerTerminalCustody *traceT=ctx.pointerTerminalCustody;
    CjguiCaretInputSnapshot *traceA=CjguiCaptureCaretInputSnapshot(ctx);
    fprintf(stderr,"DIRECT_BEFORE branch=%d disposition=%u source=%d actual=%d sourceNode=%llu moveNode=%llu sourceRange=%lu:%lu coord=%llu:%llu generation=%llu precise=%d\n",
        ctx.caretInputBranch!=nil,traceT.lastMoveDisposition,traceA!=nil,CjguiCaretSnapshotMatchesActual(ctx,traceA),
        (unsigned long long)traceA.candidate.nodeId,(unsigned long long)traceT.lastMove.nodeId,
        (unsigned long)traceA.selection.location,(unsigned long)traceA.selection.length,
        (unsigned long long)traceT.lastMove.coordinateEpoch,(unsigned long long)traceT.lastMove.coordinateSessionGeneration,
        (unsigned long long)ctx.sessionGeneration,traceT.lastMove.hasPrecisePointer);
    NSEvent *t=OriginalCommandKey(ctx,@"t",17);[ctx.window sendEvent:t];
    fprintf(stderr,"DIRECT_AFTER branch=%d markedId=%llu direct=%d before=%d\n",ctx.caretInputBranch!=nil,
        (unsigned long long)traceT.markedCompositionId,traceT.markedFromDirectInstalledMove,
        ((CJGuiInternalComposableInputProxy *)o.inputProxy).compositionSourceBefore!=nil);
    BOOL marked=originalContextCalls==before+1 && o.inputProxy.hasMarkedText && ((CJGuiInternalComposableInputProxy *)o.inputProxy).compositionSessionOwned;
    BOOL next=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],
        NSMakePoint(differentPoint ? 60 : 40,150),o.pointerCaptureGestureEpoch);
    CJGuiInternalQueuedInteraction *latest=ctx.pointerTerminalCustody.lastMove;
    NSEvent *probe=OriginalCommandKey(ctx,@"i",34);
    if(!differentPoint && !missingReceipt) {
        uint64_t saved=latest.coordinateEpoch;latest.coordinateEpoch++;
        CHECK(CjguiRetainMarkedMoveSuccessor(ctx,probe,nil)==0,"direct_marked_wrong_coordinate_cannot_borrow_proof");latest.coordinateEpoch=saved;
        saved=latest.pointerStreamBindingEpoch;latest.pointerStreamBindingEpoch++;
        CHECK(CjguiRetainMarkedMoveSuccessor(ctx,probe,nil)==0,"direct_marked_wrong_gesture_cannot_borrow_proof");latest.pointerStreamBindingEpoch=saved;
        saved=latest.nodeId;latest.nodeId++;
        CHECK(CjguiRetainMarkedMoveSuccessor(ctx,probe,nil)==0,"direct_marked_wrong_node_cannot_borrow_proof");latest.nodeId=saved;
        NSEvent *shortcut=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:ctx.window.windowNumber context:nil characters:@"s" charactersIgnoringModifiers:@"s"
            isARepeat:NO keyCode:1];
        CHECK(CjguiRetainMarkedMoveSuccessor(ctx,shortcut,nil)==0,"direct_marked_shortcut_not_captured");
    }
    int firstPump=0,movePump=0,refused=0;
    if(afterRefusal) {
        firstPump=cjgui_internal_renderer_pump_event(token,0,&e);
        movePump=cjgui_internal_renderer_pump_event(token,0,&e);
        CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
        CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,.gesture=q.pointerStreamBindingEpoch,
            .first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,.previous=q.pointerStreamPreviousSequence,
            .coordinate=q.coordinateEpoch,.scene=q.projectionVersion,.nodeId=q.nodeId,.resourceId=q.resourceId,
            .nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
        refused=cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin);
        CHECK(refused==0 && traceT.lastMoveDisposition==2 && o.pointerCaptureActive && o.inputProxy.hasMarkedText,
            "direct_marked_exact_M2_refused_before_late_keys");
    }
    NSArray *letters=@[@"i",@"a",@"n"];unsigned short codes[]={34,0,45};
    NSMutableArray<CjguiOriginalCommandKey *> *keys=[NSMutableArray new];
    for(NSUInteger j=0;j<letters.count;j++) {
        NSEvent *down=OriginalCommandKey(ctx,letters[j],codes[j]);[ctx.window sendEvent:down];
        if(ctx.pendingInteractions.lastObject.originalCommandKey)[keys addObject:ctx.pendingInteractions.lastObject.originalCommandKey];
        NSEvent *up=[NSEvent keyEventWithType:NSEventTypeKeyUp location:NSZeroPoint modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber context:nil
            characters:letters[j] charactersIgnoringModifiers:letters[j] isARepeat:NO keyCode:codes[j]];
        [ctx.window sendEvent:up];
        if(ctx.pendingInteractions.lastObject.originalCommandKey)[keys addObject:ctx.pendingInteractions.lastObject.originalCommandKey];
    }
    CjguiOriginalCommandKey *key=keys.firstObject;
    if(!afterRefusal) {
        firstPump=cjgui_internal_renderer_pump_event(token,0,&e);
        movePump=cjgui_internal_renderer_pump_event(token,0,&e);
        CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
        CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,.gesture=q.pointerStreamBindingEpoch,
            .first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,.previous=q.pointerStreamPreviousSequence,
            .coordinate=q.coordinateEpoch,.scene=q.projectionVersion,.nodeId=q.nodeId,.resourceId=q.resourceId,
            .nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
        refused=cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin);
    }
    BOOL keyRefused=key.refusalReason!=nil;before=originalContextCalls;
    for(int tries=0;tries<30;tries++) {
        BOOL done=YES;for(CjguiOriginalCommandKey *item in keys)if(item.phase!=2){done=NO;break;}
        if(done)break;(void)cjgui_internal_renderer_pump_event(token,0,&e);
    }
    BOOL allDone=keys.count==6,allRefused=keys.count==6,allUpsDispatched=keys.count==6,noneRefused=keys.count==6;
    for(CjguiOriginalCommandKey *item in keys) {
        allDone=allDone && item.phase==2;allRefused=allRefused && item.refusalReason!=nil;noneRefused=noneRefused && !item.refusalReason;
        if(item.event.type==NSEventTypeKeyUp)allUpsDispatched=allUpsDispatched && item.originalDefaultDispatched;
    }
    fprintf(stderr,"DIRECT_MARKED_OBSERVE mode=%d marked=%d next=%d pumps=%d:%d refused=%d key_refused=%d calls=%d keys=%lu done=%d\n",
        mode,marked,next,firstPump,movePump,refused,keyRefused,originalContextCalls-before,(unsigned long)keys.count,allDone);
    CHECK(marked && next && keys.count==6 && refused==0,"direct_marked_exact_original_and_real_later_move_reached");
    if(differentPoint || missingReceipt) CHECK(allRefused && originalContextCalls==before,
        differentPoint ? "direct_marked_different_point_remains_refused" : "direct_marked_missing_actual_receipt_remains_refused");
    else {
        CHECK(noneRefused && allDone && allUpsDispatched && originalContextCalls==before+3,
            "direct_marked_same_point_three_context_down_three_original_up_once");
        [o endPointerCaptureAtPoint:NSMakePoint(40,150) cancelled:YES];
        CHECK(!o.pointerCaptureActive && CjguiRetainMarkedMoveSuccessor(ctx,OriginalCommandKey(ctx,@"z",6),nil)==0,
            "direct_marked_real_cancel_cannot_revive_old_move");
    }
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);CjguiReleaseSession(token);
}

static void PointerPendingTThenSameMoveSixKeys(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt receipt={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&receipt);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t token=ctx.rendererSessionToken;CjguiInternalRendererEvent e={0};
    BOOL started=[o focusCommittedNodeId:403] && !CjguiCaptureCaretInputSnapshot(ctx) &&
        [o beginPointerCaptureForNode:o.nodes[1] atPoint:NSMakePoint(20,150)] &&
        cjgui_internal_renderer_pump_event(token,0,&e)==0 && e.kind==37;
    uint64_t begin=started ? FreezeActualPointer(ctx,1,1,4) : 0;
    if(!begin || !InstallActualPointerB(ctx,begin,2,2,2,0)){CHECK(NO,"pending_t_group_begin");CjguiReleaseSession(token);return;}
    BOOL moved=CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    NSEvent *t=OriginalCommandKey(ctx,@"t",17);[ctx.window sendEvent:t];
    CjguiOriginalCommandKey *first=ctx.pendingInteractions.lastObject.originalCommandKey;
    moved=moved && CjguiEnqueueComposableCapturedPointerInteraction(ctx,38,o.nodes[1],NSMakePoint(40,150),o.pointerCaptureGestureEpoch);
    NSArray *letters=@[@"i",@"a",@"n"];unsigned short codes[]={34,0,45};
    NSMutableArray<CjguiOriginalCommandKey *> *keys=[NSMutableArray new];
    for(NSUInteger j=0;j<letters.count;j++) {
        [ctx.window sendEvent:OriginalCommandKey(ctx,letters[j],codes[j])];
        if(ctx.pendingInteractions.lastObject.originalCommandKey)[keys addObject:ctx.pendingInteractions.lastObject.originalCommandKey];
        NSEvent *up=[NSEvent keyEventWithType:NSEventTypeKeyUp location:NSZeroPoint modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber context:nil
            characters:letters[j] charactersIgnoringModifiers:letters[j] isARepeat:NO keyCode:codes[j]];
        [ctx.window sendEvent:up];
        if(ctx.pendingInteractions.lastObject.originalCommandKey)[keys addObject:ctx.pendingInteractions.lastObject.originalCommandKey];
    }
    CHECK(moved && first.event==t && first.phase==0 && keys.count==6 && !o.inputProxy.hasMarkedText,
        "pending_t_M2_six_raw_events_precede_first_interpretation");
    if(cjgui_internal_renderer_pump_event(token,0,&e)!=0 || e.kind!=38){CHECK(NO,"pending_t_group_M1");CjguiReleaseSession(token);return;}
    uint64_t update=FreezeActualPointer(ctx,2,2,2);
    if(!update || !InstallActualPointerB(ctx,update,2,4,3,0)){CHECK(NO,"pending_t_group_install");CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    originalContextHandleIMP=method_setImplementation(method,(IMP)DirectMarkedContextHandle);
    ctx.pointerTerminalCustody.markedFromDirectInstalledMove=YES; // prior cohort flag; new retained marked must reset it
    int before=originalContextCalls;(void)cjgui_internal_renderer_pump_event(token,0,&e);
    BOOL marked=first.phase==2 && originalContextCalls==before+1 && o.inputProxy.hasMarkedText;
    CHECK(marked && !ctx.pointerTerminalCustody.markedFromDirectInstalledMove,
        "new_retained_marked_cohort_resets_prior_direct_flag");
    int movePump=cjgui_internal_renderer_pump_event(token,0,&e);
    CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
    CjguiInternalPointerSelectionOrigin origin={.generation=q.pointerStreamSessionGeneration,.gesture=q.pointerStreamBindingEpoch,
        .first=q.pointerStreamFirstSequence,.last=q.pointerStreamLastSequence,.previous=q.pointerStreamPreviousSequence,
        .coordinate=q.coordinateEpoch,.scene=q.projectionVersion,.nodeId=q.nodeId,.resourceId=q.resourceId,
        .nodeKind=q.nodeKind,.phase=q.pointerStreamPhase};
    int refused=cjgui_internal_renderer_refuse_pointer_selection_update_origin(token,&origin);
    before=originalContextCalls;
    for(int tries=0;tries<30;tries++) {BOOL done=YES;for(CjguiOriginalCommandKey *item in keys)if(item.phase!=2){done=NO;break;}
        if(done)break;(void)cjgui_internal_renderer_pump_event(token,0,&e);}
    BOOL all=keys.count==6;for(CjguiOriginalCommandKey *item in keys)all=all && item.phase==2 && !item.refusalReason &&
        (item.event.type!=NSEventTypeKeyUp || item.originalDefaultDispatched);
    fprintf(stderr,"PENDING_T_GROUP marked=%d move_pump=%d refused=%d count=%lu context_down=%d all=%d\n",
        marked,movePump,refused,(unsigned long)keys.count,originalContextCalls-before,all);
    CHECK(marked && movePump==0 && refused==0 && all && originalContextCalls==before+3,
        "pending_t_same_move_six_original_events_survive_one_by_one");
    originalCallbackFault=0;method_setImplementation(method,originalContextHandleIMP);CjguiReleaseSession(token);
}

// Controlled NSTextInputContext/owner, real unshown Window, raw FIFO and transfer APIs.
static BOOL DirectTextContext(id input,SEL selector,NSEvent *event) {
    (void)input;(void)selector;originalContextCalls++;
    CJGuiInternalSession *ctx=((CJGuiInternalWindow *)event.window).cjguiSession;
    CJGuiInternalComposableInputHost *host=ctx.composableSceneOverlay.inputHost;
    if(event.keyCode==0){[host setMarkedText:@"a" selectedRange:NSMakeRange(1,0) replacementRange:NSMakeRange(NSNotFound,0)];return YES;}
    if(event.keyCode==49){[host insertText:@"啊" replacementRange:NSMakeRange(NSNotFound,0)];return YES;}
    if(event.keyCode==43){[host insertText:@"，" replacementRange:NSMakeRange(NSNotFound,0)];return YES;}
    if(event.keyCode==46){[host insertText:@"m" replacementRange:NSMakeRange(NSNotFound,0)];return YES;}
    return YES;
}
static void DirectTextRealInstall(id<MTLDevice> device,BOOL late) {
    CjguiInternalSelectionTransferReceipt initial={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&initial);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t token=ctx.rendererSessionToken;CjguiInternalRendererEvent e={0};
    BOOL focused=[o focusCommittedNodeId:402];CjguiCaretInputSnapshot *a=CjguiCaptureCaretInputSnapshot(ctx);
    BOOL baseline=focused && !o.pointerCaptureActive && !ctx.pointerTerminalCustody && a &&
        CjguiCaretSnapshotMatchesActual(ctx,a) && ctx.selectionReceiptTransferId==a.candidate.nonce &&
        a.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    fprintf(stderr,"DIRECT_BASE focus=%d active=%d custody=%d actual=%d match=%d receipt=%llu nonce=%llu binding=%llu body=%s\n",
        focused,o.pointerCaptureActive,ctx.pointerTerminalCustody!=nil,a!=nil,CjguiCaretSnapshotMatchesActual(ctx,a),
        (unsigned long long)ctx.selectionReceiptTransferId,(unsigned long long)a.candidate.nonce,
        (unsigned long long)a.candidate.bindingEpoch,o.inputProxy.string.UTF8String);
    CHECK(baseline,"direct_text_real_installed_source_without_pointer_capture");
    if(!baseline){CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    IMP old=method_setImplementation(method,(IMP)DirectTextContext);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"a",0)];
    BOOL marked=o.inputProxy.hasMarkedText && ((CJGuiInternalComposableInputProxy *)o.inputProxy).compositionSessionOwned;
    [ctx.window sendEvent:OriginalCommandKey(ctx,@" ",49)];
    CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
    CJGuiInternalQueuedInteraction *terminal=episode.presentationTerminal;
    BOOL setup=marked && !o.inputProxy.hasMarkedText && episode && episode.directSource && !episode.pointer &&
        terminal.compositionPhase==CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT;
    CHECK(setup,"direct_text_real_marked_terminal_freezes_actual_installed_source");
    if(!setup){fprintf(stderr,"DIRECT_TERMINAL marked=%d episode=%d direct=%d terminal=%d body=%s\n",marked,episode!=nil,
        episode.directSource!=nil,terminal!=nil,o.inputProxy.string.UTF8String);method_setImplementation(method,old);CjguiReleaseSession(token);return;}
    uint64_t window=episode.presentationWindow,comp=terminal.compositionId,binding=terminal.bindingEpoch,node=terminal.nodeId;
    int64_t resource=terminal.resourceId;uint32_t kind=terminal.nodeKind;
    NSEvent *comma=OriginalCommandKey(ctx,@"，",43);CjguiOriginalCommandKey *raw=nil;
    if(!late){int held=CjguiRetainOriginalCommandKey(ctx,comma,NO);raw=ctx.pendingInteractions.lastObject.originalCommandKey;
        CHECK(held==1 && raw.event==comma && !raw.completedB && !raw.refusalReason,
            "direct_text_early_exact_comma_held_before_owner_install");}
    int64_t context=(int64_t)a.candidate.contextEpoch,version=a.acceptedVersion+1,mirror=(int64_t)a.candidate.mirrorRevision+1;
    int64_t caret=(int64_t)o.inputProxy.selectedRange.location;
    int wrongContext=cjgui_internal_renderer_accept_pointer_presentation_commit(token,window,comp,binding,node,resource,kind,
        1,2,context+1,version,mirror,3,caret,caret);
    int wrongBinding=cjgui_internal_renderer_accept_pointer_presentation_commit(token,window,comp,binding+1,node,resource,kind,
        1,2,context,version,mirror,3,caret,caret);
    CHECK(wrongContext==CJGUI_INTERNAL_RENDERER_SCENE_STALE && wrongBinding==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
        !episode.presentationAccepted,"direct_text_wrong_context_and_binding_cannot_accept");
    int accepted=cjgui_internal_renderer_accept_pointer_presentation_commit(token,window,comp,binding,node,resource,kind,
        1,2,context,version,mirror,3,caret,caret);
    CHECK(accepted==0 && episode.presentationAccepted,"direct_text_owner_simulated_exact_decision_accepted");
    for(int i=0;i<10 && ctx.pendingInteractions.count;i++) {
        if(ctx.pendingInteractions.firstObject.originalCommandKey)break;
        (void)cjgui_internal_renderer_pump_event(token,0,&e);
    }
    CJGuiInternalComposableSceneNode *target=o.nodes[1];target.value=o.inputProxy.string;
    uint64_t transfer=0;int created=cjgui_internal_renderer_selection_transfer_create(token,&transfer);
    NSData *body=[target.value dataUsingEncoding:NSUTF8StringEncoding];
    CjguiInternalSelectionTransferCandidate c=CaptureCandidateForTarget(ctx,transfer,ctx.composableSceneVersion,0,body);
    c.sourceOwnerVersion=version;c.sourceMirrorRevision=mirror;c.targetAnchor16=(uint32_t)caret;c.targetFocus16=(uint32_t)caret;
    uint8_t bytes[65536]={0};int capture=created==0?cjgui_internal_renderer_selection_transfer_capture_current(token,&c,bytes,sizeof(bytes)):-1;
    int publish=capture==0?cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer):-1;
    CjguiInternalSelectionTransferReceipt next={0};
    int installed=publish==0?cjgui_internal_renderer_selection_transfer_install_b(token,transfer,&next):-1;
    if(installed==0) {
        int wrongTicket=cjgui_internal_renderer_complete_pointer_presentation_commit(token,window,comp,binding,node,resource,kind,
            1,3,context,version,mirror,3,caret,caret,&next,3);
        int oldReceipt=cjgui_internal_renderer_complete_pointer_presentation_commit(token,window,comp,binding,node,resource,kind,
            1,2,context,version,mirror,3,caret,caret,&initial,3);
        CHECK(wrongTicket==CJGUI_INTERNAL_RENDERER_SCENE_STALE && oldReceipt==CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
            !episode.presentationReady && (late || (!raw.completedB && !raw.refusalReason)),
            "direct_text_wrong_ticket_and_old_receipt_cannot_release");
    }
    if(installed==0)fprintf(stderr,"DIRECT_BEFORE_COMPLETE ep_same=%d identity=%d client=%d proxy_same=%d host_same=%d generation=%llu:%llu receipt=%llu:%llu version=%lld:%lld revision=%lld focus=%d\n",
        ctx.pointerPresentationEpisode==episode,CjguiPointerPresentationIdentity(ctx,episode,window,comp,binding,node,resource,kind),
        CjguiPresentationEpisodeClientIsCurrent(ctx,episode),episode.directSource.selection.proxy==o.inputProxy,
        episode.directSource.host==o.inputHost,(unsigned long long)episode.directSource.selection.candidate.rendererSessionGeneration,
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)next.transferId,(unsigned long long)ctx.selectionReceiptTransferId,
        (long long)version,(long long)ctx.selectionReceiptOwnerVersion,(long long)ctx.selectionReceiptOwnerRevision,ctx.window.isKeyWindow);
    int complete=installed==0?cjgui_internal_renderer_complete_pointer_presentation_commit(token,window,comp,binding,node,resource,kind,
        1,2,context,version,mirror,3,caret,caret,&next,3):-1;
    fprintf(stderr,"DIRECT_INSTALL late=%d accept=%d create=%d capture=%d publish=%d install=%d complete=%d transfer=%llu prior=%llu\n",
        late,accepted,created,capture,publish,installed,complete,(unsigned long long)next.transferId,(unsigned long long)a.candidate.nonce);
    CHECK(created==0 && capture==0 && publish==0 && installed==0 && complete==0 && next.transferId!=a.candidate.nonce,
        "direct_text_same_new_owner_decision_actual_B_installed");
    if(installed==0){uint8_t need=0;(void)cjgui_internal_renderer_finish_selection_paint_publication(token,transfer,ctx.sessionGeneration,
        next.bindingEpoch,next.proxyGeneration,next.selectionRevision,version,3,1,&need);}
    if(created==0){(void)cjgui_internal_renderer_selection_transfer_discard_capsule(token,transfer);
        (void)cjgui_internal_renderer_selection_transfer_release(token,transfer);}
    int before=originalContextCalls;
    if(late)[ctx.window sendEvent:OriginalCommandKey(ctx,@"m",46)];
    else for(int i=0;i<10 && raw.phase==0;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
    BOOL once=originalContextCalls==before+1 && [o.inputProxy.string containsString:late?@"m":@"，"];
    CHECK(once && (late || (raw.phase==2 && !raw.refusalReason)),
        late?"direct_text_late_normal_key_runs_once_after_install":"direct_text_early_same_original_comma_runs_once_after_install");
    method_setImplementation(method,old);CjguiReleaseSession(token);
}

static void DirectTextReadonlyMustNotArm(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt initial={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&initial);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    BOOL baseline=[o focusCommittedNodeId:402] && !o.pointerCaptureActive && !ctx.pointerTerminalCustody &&
        CjguiCaretSnapshotMatchesActual(ctx,CjguiCaptureCaretInputSnapshot(ctx));
    CHECK(baseline,"direct_text_readonly_real_installed_source_setup");
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    IMP old=method_setImplementation(method,(IMP)DirectTextContext);
    [o.inputProxy setEditable:NO];
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"a",0)];
    [ctx.window sendEvent:OriginalCommandKey(ctx,@" ",49)];
    CJGuiInternalComposableInputProxy *proxy=(id)o.inputProxy;
    CHECK(!ctx.pointerPresentationEpisode && !proxy.presentationCompositionSource,
        "direct_text_readonly_source_cannot_arm_episode");
    method_setImplementation(method,old);CjguiReleaseSession(ctx.rendererSessionToken);
}

static void DirectTextFocusLossExactRefusal(id<MTLDevice> device) {
    CjguiInternalSelectionTransferReceipt initial={0};
    CJGuiInternalSession *ctx=PointerTerminalFixture(device,&initial);if(!ctx)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;uint64_t token=ctx.rendererSessionToken;
    BOOL baseline=[o focusCommittedNodeId:402] && !o.pointerCaptureActive && !ctx.pointerTerminalCustody &&
        CjguiCaretSnapshotMatchesActual(ctx,CjguiCaptureCaretInputSnapshot(ctx));
    if(!baseline){CHECK(NO,"focus_loss_installed_text_setup");CjguiReleaseSession(token);return;}
    Method method=class_getInstanceMethod(NSTextInputContext.class,@selector(handleEvent:));
    IMP old=method_setImplementation(method,(IMP)DirectTextContext);
    [ctx.window sendEvent:OriginalCommandKey(ctx,@"a",0)];[ctx.window sendEvent:OriginalCommandKey(ctx,@" ",49)];
    CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
    CJGuiInternalQueuedInteraction *terminal=episode.presentationTerminal;
    NSEvent *comma=OriginalCommandKey(ctx,@"，",43);int held=CjguiRetainOriginalCommandKey(ctx,comma,NO);
    CjguiOriginalCommandKey *raw=ctx.pendingInteractions.lastObject.originalCommandKey;
    BOOL armed=episode.directSource && terminal && held==1 && raw.event==comma && !raw.refusalReason && !raw.completedB;
    CHECK(armed,"focus_loss_real_direct_terminal_and_old_comma_armed");
    if(!armed){method_setImplementation(method,old);CjguiReleaseSession(token);return;}
    uint64_t window=episode.presentationWindow,comp=terminal.compositionId,binding=terminal.bindingEpoch,node=terminal.nodeId;
    int64_t resource=terminal.resourceId;uint32_t kind=terminal.nodeKind;
    BOOL focused=[o focusCommittedNodeId:403];
    BOOL other=focused && ctx.window.isKeyWindow && !CjguiInputProxyIsFirstResponder(o);
    int wrong=cjgui_internal_renderer_refuse_pointer_presentation_commit(token,window,comp+1,binding,node,resource,kind);
    BOOL isolated=wrong==CJGUI_INTERNAL_RENDERER_SCENE_STALE && !raw.refusalReason && !episode.presentationRefused;
    int exact=cjgui_internal_renderer_refuse_pointer_presentation_commit(token,window,comp,binding,node,resource,kind);
    BOOL settled=exact==CJGUI_INTERNAL_RENDERER_OK && raw.refusalReason && episode.presentationRefused;
    CjguiInternalRendererEvent e={0};for(int i=0;i<10 && raw.phase==0;i++)(void)cjgui_internal_renderer_pump_event(token,0,&e);
    fprintf(stderr,"FOCUS_OLD_TICKET other=%d wrong=%d isolated=%d exact=%d settled=%d phase=%u reason=%s\n",
        other,wrong,isolated,exact,settled,raw.phase,raw.refusalReason.UTF8String?:"-");
    CHECK(other,"focus_loss_other_real_control_gets_focus");
    CHECK(isolated,"focus_loss_wrong_ticket_cannot_refuse_old_waiter");
    CHECK(settled && raw.phase==2,"focus_loss_exact_refusal_retires_old_waiter");
    CjguiInternalSelectionTransferReceipt fresh={0};BOOL installed=InstallButtonContextA(ctx,&fresh);
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;uint8_t need=0;
    int published=installed?cjgui_internal_renderer_finish_selection_paint_publication(token,fresh.transferId,
        ctx.sessionGeneration,fresh.bindingEpoch,fresh.proxyGeneration,fresh.selectionRevision,
        basis.candidate.ownerVersion,1,1,&need):-1;
    CjguiCaretInputSnapshot *now=CjguiCaptureCaretInputSnapshot(ctx);
    BOOL actual=installed && published==0 && now && CjguiCaretSnapshotMatchesActual(ctx,now) &&
        CjguiInputProxyIsFirstResponder(o);
    NSString *beforeText=o.inputProxy.string;NSRange selection=o.inputProxy.selectedRange;
    NSString *expected=actual && NSMaxRange(selection)<=beforeText.length ?
        [beforeText stringByReplacingCharactersInRange:selection withString:@"m"] : nil;
    int beforeCalls=originalContextCalls;if(actual)[ctx.window sendEvent:OriginalCommandKey(ctx,@"m",46)];
    BOOL written=expected && originalContextCalls==beforeCalls+1 && [o.inputProxy.string isEqualToString:expected];
    fprintf(stderr,"FOCUS_NEW_B installed=%d published=%d actual=%d calls=%d selection=%lu:%lu expected=%s body=%s\n",
        installed,published,actual,originalContextCalls-beforeCalls,(unsigned long)selection.location,
        (unsigned long)selection.length,expected.UTF8String?:"-",o.inputProxy.string.UTF8String?:"-");
    CHECK(actual && written,"focus_loss_next_key_uses_new_actual_text_selection_once");
    method_setImplementation(method,old);CjguiReleaseSession(token);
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
        PointerPendingTThenSameMoveSixKeys(device);
        PointerInstalledMoveDirectMarkedLaterMove(device,0);
        PointerInstalledMoveDirectMarkedLaterMove(device,1);
        PointerInstalledMoveDirectMarkedLaterMove(device,2);
        PointerInstalledMoveDirectMarkedLaterMove(device,3);
        PointerHeldMoveUnchangedAndRefused(device,0);
        PointerHeldMoveUnchangedAndRefused(device,1);
        PointerHeldMoveUnchangedAndRefused(device,2);
        PointerHeldMoveMarkedSource(device,0);
        PointerHeldMoveMarkedSource(device,1);
        PointerHeldMoveMarkedSource(device,2);
        PointerHeldMoveNestedPumpBeforeFreeze(device);
        PointerHeldMoveTwoOriginalKeys(device);
        PointerHeldMarkedContinuesAfterUp(device,NO);
        PointerHeldMarkedContinuesAfterUp(device,YES);
        PointerMarkedSurvivesEndRefusal(device,NO);
        PointerMarkedSurvivesEndRefusal(device,YES);
        PointerEndRefusalStillSettlesDependentKey(device,NO);
        PointerEndRefusalStillSettlesDependentKey(device,YES);
        PointerMovePublishAbortContinuesGesture(device,0);
        PointerMovePublishAbortContinuesGesture(device,1);
        PointerMovePublishAbortContinuesGesture(device,2);
        PointerMovePublishAbortContinuesGesture(device,3);
        PointerMovePublishAbortContinuesGesture(device,4);
        PointerHeldMoveDoesNotBorrowEndProof(device);
        PointerHeldMoveRetiresQueuedOldBranch(device);
        PointerHeldMarkedContinuesAfterLaterMove(device,NO,NO);
        PointerHeldMarkedContinuesAfterLaterMove(device,NO,YES);
        PointerHeldMarkedContinuesAfterLaterMove(device,YES,NO);
        PointerPresentationActualReceiptControl(device,0);
        PointerPresentationActualReceiptControl(device,1);
        PointerPresentationActualReceiptControl(device,2);
        PointerPresentationActualReceiptControl(device,3);
        PointerPresentationActualReceiptControl(device,4);
        DirectTextRealInstall(device, NO);
        DirectTextRealInstall(device, YES);
        DirectTextReadonlyMustNotArm(device);
        DirectTextFocusLossExactRefusal(device);
        PointerHeldPlainAfterUpWaitsForEnd(device);
        PointerHeldMoveNewGestureRefusesOldKey(device);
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
