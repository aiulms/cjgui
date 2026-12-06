// Draft fixture to place in a private copy of runtime/cjgui/native/tests.
// Builds with the normal transfer implementation and its existing paint fixture.
// The isolated Window type provides key-window identity without activation.
// Only the owner version/choice response is synthesized. AppKit is real.
#define CJGUI_PREFIX_NO_MAIN 1
#import "composable_prefix_present_handoff_test.m"

@interface OwnerPasteFixtureWindow : NSWindow
@end
@implementation OwnerPasteFixtureWindow
- (BOOL)isKeyWindow { return YES; }
@end

static NSData *OwnerPasteBytes(NSString *text) {
    return [text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
}

static BOOL InstallPasteFixtureA(CJGuiInternalSession *ctx, CjguiInternalSelectionTransferReceipt *receipt) {
    uint64_t token=ctx.rendererSessionToken,transfer=0;
    if (cjgui_internal_renderer_selection_transfer_create(token,&transfer)!=0) return NO;
    NSData *body=OwnerPasteBytes(ctx.composableSceneOverlay.nodes[1].value);
    CjguiInternalSelectionTransferCandidate c=CaptureCandidateForTarget(ctx,transfer,1,0,body);
    c.targetAnchor16=0;c.targetFocus16=0;
    uint8_t actual[65536]={0};
    CjguiInternalRendererStatus status=cjgui_internal_renderer_selection_transfer_capture_current(token,&c,actual,sizeof(actual));
    if (status==0) status=cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer);
    if (status==0) status=cjgui_internal_renderer_selection_transfer_install_b(token,transfer,receipt);
    (void)cjgui_internal_renderer_selection_transfer_discard_capsule(token,transfer);
    (void)cjgui_internal_renderer_selection_transfer_release(token,transfer);
    return status==0;
}

static void OwnerPasteCase(id<MTLDevice> device, BOOL overflow, BOOL invalidate, BOOL early, BOOL ordinaryIME) {
    CJGuiInternalSession *ctx=ProductionFixture(device);
    CjguiInternalSelectionTransferReceipt receipt={0};
    CHECK(ctx && InstallPasteFixtureA(ctx,&receipt), "paste_actual_A_installed");
    if (!ctx || !ctx.installedRangeBasis.hasReceipt) return;
    uint64_t token=ctx.rendererSessionToken;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    uint8_t needs=0;
    CHECK(cjgui_internal_renderer_finish_selection_paint_publication(token,basis.selectionTransferId,
        ctx.sessionGeneration,basis.candidate.bindingEpoch,basis.proxyGeneration,basis.selectionRevision,
        10,1,1,&needs)==0, "paste_actual_A_receipt_published");
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    [ctx.pendingInteractions removeAllObjects];
    NSData *a=OwnerPasteBytes(o.inputProxy.string);
    CHECK(a.length>0 && a.length<65536 && o.inputProxy.selectedRange.location==0 &&
        o.inputProxy.selectedRange.length==0, "paste_actual_A_is_bounded_and_selection_collapsed");
    if (ordinaryIME) {
        [o.inputProxy setMarkedText:@"tian" selectedRange:NSMakeRange(4, 0)
            replacementRange:NSMakeRange(NSNotFound, 0)];
        [o.inputProxy insertText:@"天" replacementRange:NSMakeRange(NSNotFound, 0)];
        BOOL leakedOwnerPaste=NO;
        for (CJGuiInternalQueuedInteraction *entry in ctx.pendingInteractions)
            leakedOwnerPaste |= entry.installedRangeIntent.value.flags==6u;
        CHECK(!leakedOwnerPaste, "ordinary_IME_has_no_owner_first_paste");
        CjguiReleaseSession(token);return;
    }

    NSUInteger n=65536-a.length+(overflow?1:0);
    NSString *payload=[@"" stringByPaddingToLength:n withString:@"x" startingAtIndex:0];
    NSPasteboard *privateBoard=[NSPasteboard pasteboardWithUniqueName];
    [privateBoard declareTypes:@[NSPasteboardTypeString] owner:nil];
    CHECK([privateBoard setString:payload forType:NSPasteboardTypeString], "paste_private_board_written");
    NSInteger boardStamp=privateBoard.changeCount;
    CHECK([o.inputProxy readSelectionFromPasteboard:privateBoard], "paste_normal_proxy_reads_private_board");
    CHECK(privateBoard.changeCount==boardStamp &&
        [[privateBoard stringForType:NSPasteboardTypeString] isEqualToString:payload], "paste_does_not_change_board");

    NSData *afterAdmission=OwnerPasteBytes(o.inputProxy.string);
    CHECK(afterAdmission.length==(overflow ? a.length : 65536),
        overflow ? "paste_owner_first_never_expands_NSTextStorage" : "paste_under_cap_keeps_AppKit_range_path");
    if (early) {
        [o.inputProxy insertText:@"Y" replacementRange:NSMakeRange(NSNotFound, 0)];
        CHECK([OwnerPasteBytes(o.inputProxy.string) isEqualToData:a], "early_successor_does_not_write_old_A");
    }
    CjguiInternalRendererEvent event={0};
    CjguiInternalInstalledRangeIntent q={0};
    CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==51 &&
        cjgui_internal_renderer_claim_last_pumped_range(token,basis.candidate.nodeId,basis.candidate.resourceId,
            basis.candidate.bindingEpoch,basis.candidate.installedSceneVersion,&q)==0 && q.seq &&
        q.nonce==basis.selectionTransferId && q.flags==(overflow?6u:2u) && q.replacementUtf8Length==n,
        "paste_has_original_kind51_nonce_sequence_and_length");
    if (!q.seq) { CjguiReleaseSession(token);return; }
    if (invalidate) [o.inputProxy setSelectedRange:NSMakeRange(1,0)];
    uint64_t me=0;
    CjguiInternalRendererStatus begin=cjgui_internal_renderer_owner_handoff_begin(token,"paste-fixture",1,
        q.windowInstanceToken,q.contextEpoch,q.bindingEpoch,10,q.nonce,q.seq,&me);
    if (invalidate) {
        CHECK(begin==CJGUI_INTERNAL_RENDERER_SCENE_STALE && !me, "paste_invalidated_A_never_calls_owner");
        CHECK(cjgui_internal_renderer_ack_installed_range(token,&q,0,10)==0, "paste_invalid_A_refusal_is_terminal");
        CjguiReleaseSession(token);return;
    }
    CHECK(begin==0 && me, "paste_real_owner_handoff_begins_from_original_q");
    if (begin!=0) { CjguiReleaseSession(token);return; }
    CHECK(cjgui_internal_renderer_ack_installed_range(token,&q,1,11)==0,
        "paste_one_actual_native_ACK_of_synthetic_owner_version");
    CHECK(cjgui_internal_renderer_ack_installed_range(token,&q,1,11)==CJGUI_INTERNAL_RENDERER_SCENE_STALE,
        "paste_duplicate_ACK_cannot_be_consumed");
    CHECK(!overflow || ([OwnerPasteBytes(o.inputProxy.string) isEqualToData:a] &&
        [basis.sourceUtf8 isEqualToData:a] && ctx.installedRangeObservedAckVersion==11 &&
        ctx.installedRangeObservedAckSequence==q.seq), "paste_ACK_records_q_without_claiming_AppKit_body_B");
    CHECK(cjgui_internal_renderer_owner_handoff_seal(token,me,11,2,(int64_t)n,(int64_t)n,1)==0,
        "paste_native_handoff_seals_the_same_q");

    PreparePlainCandidate(ctx);
    CJGuiInternalComposableSceneNode *target=CjguiCloneComposableSceneNode(ctx,ctx.stagedComposableNodes[2],2,2);
    CjguiInternalRendererComposableNode raw=target.node;
    raw.nodeId=1013;raw.projectionVersion=2;target.node=raw;
    target.value=@"完整的有界 B";
    ctx.stagedComposableNodes[2]=target;
    CHECK(CjguiPrepareComposableTextResources(ctx)==0, "paste_B_prepared_text_only_bounded_fragment");
    uint64_t transfer=0;
    CHECK(cjgui_internal_renderer_selection_transfer_create(token,&transfer)==0, "paste_exact_B_transfer_created");
    NSData *bytes=OwnerPasteBytes(target.value);
    CjguiInternalSelectionTransferCandidate c={0};
    c.transferId=transfer;c.sourceWindowInstanceToken=q.windowInstanceToken;c.sourceOwnerVersion=11;
    c.sourceAcceptedVersion=11;c.targetNodeId=raw.nodeId;c.targetResourceId=raw.resourceId;
    c.targetNodeKind=raw.nodeKind;c.targetSceneVersion=2;c.targetAnchor16=1;c.targetFocus16=1;
    c.targetBodyUtf8=bytes.bytes;c.targetBodyUtf8Length=(uint32_t)bytes.length;
    uint8_t frozen[65536]={0};
    CjguiInternalRendererStatus capture=cjgui_internal_renderer_capture_candidate_selection(token,&c,&receipt,
        frozen,sizeof(frozen),q.contextEpoch,3,2,0);
    fprintf(stderr,"paste_fixture overflow=%d early=%d cap=%d actual_A=%lu owner_q=%llu\n",
        overflow,early,capture,(unsigned long)afterAdmission.length,(unsigned long long)q.seq);
    CHECK(capture==0, "paste_bounded_B_capture_succeeds_with_real_A");
    if (capture!=0) { CjguiReleaseSession(token);return; }
    CHECK(!overflow || (c.sourceBodyUtf8Length==a.length && memcmp(frozen,a.bytes,a.length)==0),
        "paste_B_capture_consumed_exact_bounded_A_bytes");
    CHECK(cjgui_internal_renderer_owner_handoff_bind(token,me,transfer)==0 &&
        cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer)==0, "paste_B_associated_with_handoff");
    uint8_t ready=0;
    CHECK(cjgui_internal_renderer_prepare_candidate_selection(token,transfer,0,&ready)==0 &&
        ready, "paste_B_native_install_ready");
    CjguiInternalRendererFrameObservation frame={0};
    CjguiInternalRendererStatus present=CjguiPresentComposableSceneOnMain(token,&frame);
    CHECK((present==0 || present==CJGUI_INTERNAL_RENDERER_READBACK_FAILED) &&
        ctx.selectionReceiptTransferId==transfer && ctx.selectionReceiptOwnerVersion==11 &&
        ctx.ownerSelectionHandoff.installedBCommitted && [o.inputProxy.string isEqualToString:target.value],
        "paste_B_committed_actual_responder_and_owner_receipt");
    CHECK(cjgui_internal_renderer_owner_handoff_complete(token,me,transfer,11,2,(int64_t)n,(int64_t)n)==0,
        "paste_handoff_completes_only_at_real_B");
    if (early) {
        CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==51 &&
            [o.inputProxy.string isEqualToString:@"完Y整的有界 B"], "early_successor_enters_B_exactly_once");
    } else {
        CHECK(cjgui_internal_renderer_pump_event(token,0,&event)==0 && event.kind==0,
            "paste_no_duplicate_kind51_after_real_B");
    }
    CjguiReleaseSession(token);
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    id<MTLDevice> device=MTLCreateSystemDefaultDevice(); if (!device) return 77;
    ProductionFixtureWindowClass=OwnerPasteFixtureWindow.class;
    OwnerPasteCase(device,NO,NO,NO,NO);
    OwnerPasteCase(device,YES,NO,NO,NO);
    OwnerPasteCase(device,YES,YES,NO,NO);
    OwnerPasteCase(device,YES,NO,YES,NO);
    OwnerPasteCase(device,NO,NO,NO,YES);
    return failures ? 1 : 0;
}}
