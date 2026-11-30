// One real Undo across a sealed structural body edit (feedback 3fc47188).
//
// A menu action can publish one structural edit while its original A is still
// installed. The author's first real Cmd+Z can arrive in that interval. The
// original event waits in the existing FIFO and reaches the owner exactly once,
// only after this same transaction's B is actually installed. The resident A
// never executes it, no fixed wait arranges the result, and a document switch
// retires it with zero writes.
//
// Actual producer/FIFO/Present seam, as in the sibling production tests.
#define CJGUI_ORIGINAL_KEY_CUSTODY_NO_MAIN 1
#import "composable_command_original_key_custody_production_test.m"

// The unsaved draft, and the same body after the menu action rewrote a reference.
static NSString *const kStructuralDirty=@"FGHIJ";
static NSString *const kStructuralArchived=@"FG[archived]J";
static const int64_t kStructuralBefore=10,kStructuralAfter=11,kStructuralRevision=2;

enum { kStructuralEarliest=0,kStructuralSwitch=1 };

static NSEvent *StructuralHistoryKey(CJGuiInternalSession *ctx,NSEventType type) {
    return [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:ctx.window.windowNumber
        context:nil characters:@"z" charactersIgnoringModifiers:@"z" isARepeat:NO keyCode:6];
}

// The product's history declaration on the accepted scene: Edit > Undo, Cmd+Z,
// completion policy 1, bound to the focused text node like the real command table.
static BOOL StageStructuralHistoryMenu(CJGuiInternalSession *ctx,uint64_t version) {
    uint64_t token=ctx.rendererSessionToken;
    return CjguiConfigureComposableCommandMenuOnMain(token,version,2)==0 &&
        CjguiSetComposableCommandMenuItemOnMain(token,0,"mode","Mode","","",0,0,1,0,0)==0 &&
        cjgui_internal_renderer_set_composable_command_identity(token,0,9001,403,1,
            CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON)==0 &&
        CjguiSetComposableCommandMenuItemOnMain(token,1,"archive-undo","Undo","Edit","shortcut:command+z",0,0,1,0,0)==0 &&
        cjgui_internal_renderer_set_composable_command_identity(token,1,9002,402,1,
            CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT)==0 &&
        cjgui_internal_renderer_set_composable_command_completion_policy(token,1,1)==0;
}

static BOOL StructuralUndoDeclared(CJGuiInternalSession *ctx) {
    for(CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx))
        if([item.commandId isEqualToString:@"archive-undo"])
            return item.enabled && item.completionPolicy==1 && item.declarationToken!=0;
    return NO;
}

// Stage an owner body on the focused node as the next scene, with the same
// history declaration. Nothing is committed here.
static void StageStructuralScene(CJGuiInternalSession *ctx,NSString *body,uint64_t sceneVersion) {
    uint64_t token=ctx.rendererSessionToken;
    ctx.windowContentHost=ctx.window.contentView;
    ctx.windowOpaqueFallbackView=[[NSView alloc] initWithFrame:ctx.windowContentHost.bounds];
    ctx.windowOpaqueFallbackView.wantsLayer=YES;
    [ctx.windowContentHost addSubview:ctx.windowOpaqueFallbackView positioned:NSWindowBelow relativeTo:nil];
    CJGuiInternalComposableSceneNode *target=CjguiCloneComposableSceneNode(ctx,ctx.composableNodes[1],1,sceneVersion);
    target.value=body;
    ctx.stagedComposableNodes=[ctx.composableNodes mutableCopy];ctx.stagedComposableNodes[1]=target;
    ctx.stagedComposableSceneVersion=sceneVersion;ctx.stagedComposableDataTransferVersion=sceneVersion;
    (void)StageStructuralHistoryMenu(ctx,sceneVersion);
    CHECK(cjgui_internal_renderer_stage_window_background(token,sceneVersion,0,1)==CJGUI_INTERNAL_RENDERER_OK,
        "structural_scene_staged");
}

// Capture one private B for a staged owner body. Nothing is installed here;
// the caller binds this candidate to its transaction and lets Present commit it.
static uint64_t CaptureStructuralB(CJGuiInternalSession *ctx,int64_t ownerVersion,NSString *body,
    const CjguiInternalSelectionTransferReceipt *source,uint64_t sceneVersion) {
    uint64_t token=ctx.rendererSessionToken,transfer=0;
    StageStructuralScene(ctx,body,sceneVersion);
    CjguiInternalRendererStatus created=cjgui_internal_renderer_selection_transfer_create(token,&transfer);
    CHECK(created==CJGUI_INTERNAL_RENDERER_OK,"structural_B_transfer_created");
    if(created)return 0;
    CjguiInstalledRangeState *a=ctx.installedRangeBasis;
    CjguiInternalSelectionTransferCandidate c={0};c.transferId=transfer;
    c.sourceWindowInstanceToken=a.candidate.windowInstanceToken;c.sourceOwnerVersion=ownerVersion;
    c.sourceContextEpoch=a.candidate.contextEpoch;c.sourceMirrorRevision=a.candidate.mirrorRevision;
    c.targetNodeId=402;c.targetResourceId=1;c.targetNodeKind=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    c.targetSceneVersion=sceneVersion;c.targetAnchor16=4;c.targetFocus16=4;
    NSData *bytes=[body dataUsingEncoding:NSUTF8StringEncoding];
    c.targetBodyUtf8=bytes.bytes;c.targetBodyUtf8Length=(uint32_t)bytes.length;
    uint8_t actual[65536]={0};
    CjguiInternalRendererStatus captured=cjgui_internal_renderer_capture_candidate_selection(token,&c,source,
        actual,sizeof(actual),a.candidate.contextEpoch,3,kStructuralRevision,0);
    CHECK(captured==CJGUI_INTERNAL_RENDERER_OK,"structural_B_captured_from_actual_A");
    return captured==CJGUI_INTERNAL_RENDERER_OK ? transfer : 0;
}

// Pump the real owner FIFO to empty and count only the declared Undo command.
// The C event carries no text: read the command id from the real FIFO head
// before its pump. A held original key is a NONE placeholder until its pump
// interprets it, so that head is identified by its own key event.
static NSUInteger StructuralHistoryCommands(CJGuiInternalSession *ctx,const char *label) {
    CjguiInternalRendererEvent event={0};NSUInteger undo=0,other=0;
    for(NSUInteger n=0;n<64;n++) {
        CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
        if(!head)break;
        NSString *command=head.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND ? head.formText : nil;
        BOOL undoKey=head.originalCommandKey && head.originalCommandKey.event.keyCode==6;
        CjguiInternalRendererStatus status=cjgui_internal_renderer_pump_event(ctx.rendererSessionToken,0,&event);
        if(status || event.kind==0)break;
        if(event.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
            ([command isEqualToString:@"shortcut:command+z"] || (!command && undoKey)))undo++;
        else {
            other++;fprintf(stderr,"structural other event kind=%u command=%s\n",event.kind,command.UTF8String ?: "-");
        }
    }
    fprintf(stderr,"structural pumped label=%s undo=%lu other=%lu remaining=%lu\n",label,(unsigned long)undo,
        (unsigned long)other,(unsigned long)ctx.pendingInteractions.count);
    return undo;
}

// Prepare and commit one captured B through the actual Present, then let the
// owner acknowledge that installed selection on the sealed transaction.
static BOOL PresentStructuralB(CJGuiInternalSession *ctx,uint64_t handoff,uint64_t transfer,
    uint64_t sceneVersion,int64_t ownerVersion,NSString *body) {
    uint64_t token=ctx.rendererSessionToken;
    CjguiInstalledRangeState *a=ctx.installedRangeBasis;
    uint8_t ready=0;
    CHECK(cjgui_internal_renderer_prepare_candidate_selection(token,transfer,0,&ready)==0 && ready,
        "structural_B_prepared_without_executing_held_key");
    CjguiInternalRendererFrameObservation frame={0};
    CjguiInternalRendererStatus presented=CjguiPresentComposableSceneOnMain(token,&frame);
    fprintf(stderr,"structural present status=%d installed=%llu transfer=%llu menu=%llu\n",presented,
        (unsigned long long)ctx.installedRangeBasis.selectionTransferId,(unsigned long long)transfer,
        (unsigned long long)ctx.composableCommandMenuVersion);
    CHECK((presented==CJGUI_INTERNAL_RENDERER_OK || presented==CJGUI_INTERNAL_RENDERER_READBACK_FAILED) &&
        ctx.installedRangeBasis.selectionTransferId==transfer &&
        [ctx.composableSceneOverlay.inputProxy.string isEqualToString:body] && StructuralUndoDeclared(ctx),
        "structural_B_actually_installed");
    CjguiInternalSelectionTransferReceipt actual={0};
    CHECK(cjgui_internal_renderer_candidate_selection_receipt(token,sceneVersion,transfer,&actual)==0 &&
        cjgui_internal_renderer_publish_installed_selection_owner(token,ctx.sessionGeneration,
            a.candidate.windowInstanceToken,a.candidate.contextEpoch,&actual,ownerVersion,
            kStructuralRevision)==0,"structural_actual_B_owner_revision_published");
    return !handoff || cjgui_internal_renderer_owner_handoff_complete(token,handoff,transfer,ownerVersion,
        kStructuralRevision,4,4)==CJGUI_INTERNAL_RENDERER_OK;
}

static void StructuralHistoryOnce(id<MTLDevice> device,int scenario) {
    CjguiInternalSelectionTransferReceipt receipt={0};
    CJGuiInternalSession *ctx=OriginalCommandFixture(device,&receipt);if(!ctx)return;
    uint64_t token=ctx.rendererSessionToken;
    CjguiInstalledRangeState *a=ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CHECK(CjguiInputProxyIsFirstResponder(overlay) && [overlay.inputProxy.string isEqualToString:kStructuralDirty] &&
        !ctx.ownerSelectionHandoff,"structural_unsaved_draft_has_body_focus_and_no_transaction");
    // The product declares Edit > Undo on the accepted scene before the action.
    CHECK(StageStructuralHistoryMenu(ctx,ctx.composableSceneVersion) &&
        CjguiCommitComposableCommandMenuOnMain(token)==0 && StructuralUndoDeclared(ctx),
        "structural_undo_declared_enabled_before_archive");
    // The menu action applied one structural edit. Its original A is still the installation.
    uint64_t handoff=0;
    CHECK(cjgui_internal_renderer_owner_handoff_begin(token,"woodcut-draft",1,a.candidate.windowInstanceToken,
        a.candidate.contextEpoch,a.candidate.bindingEpoch,kStructuralBefore,0,0,&handoff)==0 && handoff &&
        cjgui_internal_renderer_owner_handoff_seal(token,handoff,kStructuralAfter,kStructuralRevision,4,4,-1)==0,
        "structural_archive_sealed_while_original_A_installed");
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(!handoff || !h || h.identity!=handoff || !ctx.installedRangeBasis.hasReceipt){CjguiReleaseSession(token);return;}
    CHECK(h.sealed && !h.completed && ctx.installedRangeBasis.selectionTransferId==a.selectionTransferId &&
        [overlay.inputProxy.string isEqualToString:kStructuralDirty],
        "structural_sealed_edit_keeps_resident_A_and_unsaved_body");
    // One real Cmd+Z: original window delivery, Down then Up, nothing else typed.
    NSEvent *down=StructuralHistoryKey(ctx,NSEventTypeKeyDown),*up=StructuralHistoryKey(ctx,NSEventTypeKeyUp);
    [ctx.window sendEvent:down];[ctx.window sendEvent:up];
    CHECK(ctx.pendingInteractions.count==2 && ctx.pendingInteractions.firstObject.originalCommandKey.event==down &&
        ctx.pendingInteractions.lastObject.originalCommandKey.event==up &&
        [overlay.inputProxy.string isEqualToString:kStructuralDirty],
        "structural_first_real_undo_key_held_with_its_original_events");
    CHECK(StructuralHistoryCommands(ctx,"before_B")==0 && [overlay.inputProxy.string isEqualToString:kStructuralDirty],
        "structural_no_history_command_reaches_owner_before_this_B");
    if(scenario==kStructuralSwitch) {
        // While the key is held the author actively opens another draft in this window.
        uint64_t other=0;
        CHECK(cjgui_internal_renderer_owner_handoff_begin(token,"neighbor-draft",1,a.candidate.windowInstanceToken,
            a.candidate.contextEpoch,a.candidate.bindingEpoch,kStructuralBefore,0,0,&other)==0 && other && other!=handoff,
            "structural_author_switch_starts_another_transaction");
        CHECK(StructuralHistoryCommands(ctx,"after_switch")==0 && ctx.pendingInteractions.count==0 &&
            [overlay.inputProxy.string isEqualToString:kStructuralDirty],
            "structural_held_key_retired_by_document_switch_with_zero_write");
        CjguiReleaseSession(token);return;
    }
    // The same transaction's B: the archived body, bound to the sealed handoff and
    // committed by the actual Present. The held key still writes nothing here.
    uint64_t transfer=CaptureStructuralB(ctx,kStructuralAfter,kStructuralArchived,&receipt,2);
    CHECK(transfer && cjgui_internal_renderer_owner_handoff_bind(token,handoff,transfer)==0 &&
        cjgui_internal_renderer_selection_transfer_publish_pending(token,transfer)==0,
        "structural_same_transaction_B_bound");
    CHECK(transfer && PresentStructuralB(ctx,handoff,transfer,2,kStructuralAfter,kStructuralArchived) && h.completed,
        "structural_transaction_completes_on_its_actual_B");
    // The original Down is interpreted once its transaction's B is installed.
    NSUInteger commands=StructuralHistoryCommands(ctx,"after_completion");
    CHECK(commands==1 && [overlay.inputProxy.string isEqualToString:kStructuralArchived],
        "structural_single_undo_reaches_owner_once_after_actual_B");
    // The Up stays behind that command's owner completion and never becomes a second one.
    NSUInteger repeated=StructuralHistoryCommands(ctx,"repeat_pump");
    CHECK(repeated==0 && commands+repeated==1 && ctx.pendingInteractions.count==1 &&
        ctx.pendingInteractions.firstObject.originalCommandKey.event==up &&
        [overlay.inputProxy.string isEqualToString:kStructuralArchived],
        "structural_key_up_never_becomes_a_second_undo");
    // Closing releases the held Up's custody without interpreting it. The owner's
    // own reservation for the Undo it still holds is not this key's charge.
    uint64_t retained=ctx.retainedAfterCaretInputBytes;
    uint64_t upCharge=ctx.pendingInteractions.firstObject.originalCommandKey.chargedBytes;
    CjguiReleaseSession(token);
    CHECK(upCharge && retained-upCharge==ctx.retainedAfterCaretInputBytes,
        "structural_close_releases_the_held_key_up_without_interpreting_it");
}

int main(void) { @autoreleasepool { [NSApplication sharedApplication];id<MTLDevice> device=MTLCreateSystemDefaultDevice();
    StructuralHistoryOnce(device,kStructuralEarliest);StructuralHistoryOnce(device,kStructuralSwitch);
    fprintf(stderr,"structural_history_once_result failures=%d\n",failures);return failures?1:0; } }
