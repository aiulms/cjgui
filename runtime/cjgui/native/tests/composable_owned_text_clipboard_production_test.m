// Private AppKit pasteboard/actual installation fixture. It never uses the
// general board or calls real application activation.
#define CJGUI_PREFIX_NO_MAIN 1
#import "composable_prefix_present_handoff_test.m"

@interface OwnedClipboardFixtureWindow : NSWindow
@end
@implementation OwnedClipboardFixtureWindow
- (BOOL)isKeyWindow { return YES; }
@end

static CJGuiInternalSession *OwnedClipboardFixture(id<MTLDevice> device, int64_t ownerResource) {
    CJGuiInternalSession *ctx = ProductionFixture(device);
    if (!ctx) return nil;
    uint64_t session = ctx.rendererSessionToken;
    CjguiInternalSelectionTransferReceipt actual = {0};
    if (cjgui_internal_renderer_set_composable_owned_text_session(session, 7201, ownerResource,
            CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT, 81, 1) != 0 ||
        cjgui_internal_renderer_set_composable_owned_text_session(session, 401, 1,
            CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT, 82, 1) != 0 ||
        !InstallPrefixSelectionA(ctx, &actual)) {
        CjguiReleaseSession(session);
        return nil;
    }
    CjguiInstalledRangeState *a = ctx.installedRangeBasis;
    uint8_t needs = 0;
    if (cjgui_internal_renderer_finish_selection_paint_publication(session, a.selectionTransferId,
        ctx.sessionGeneration, a.candidate.bindingEpoch, a.proxyGeneration, a.selectionRevision,
        10, 1, 1, &needs) != 0) {
        CjguiReleaseSession(session);
        return nil;
    }
    [ctx.pendingInteractions removeAllObjects];
    return ctx;
}

static NSString *OwnedClipboardFixtureQueueKinds(
    NSArray<CJGuiInternalQueuedInteraction *> *events) {
    NSMutableArray<NSString *> *kinds = [NSMutableArray array];
    for (CJGuiInternalQueuedInteraction *event in events)
        [kinds addObject:[NSString stringWithFormat:@"%u", event.kind]];
    return [kinds componentsJoinedByString:@","];
}

static void TestOwnedTextClipboard(id<MTLDevice> device) {
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    const uint8_t tokenValue[] = "c9b18fe2c8714c3484dc7f824dbd2d73";
    NSData *token = CjguiValidateOwnedTextClipboardToken(tokenValue, sizeof(tokenValue) - 1);
    CHECK(token && CjguiPublishOwnedTextClipboardOnMain(board, token, nil), "small_private_token_published");
    CHECK(![board availableTypeFromArray:@[NSPasteboardTypeString]] &&
        [CjguiOwnedTextClipboardCurrentToken(board) isEqualToData:token], "token_owns_no_ordinary_plain_text");

    NSString *plain = [NSString stringWithFormat:@"中%C尾", (unichar)0];
    CHECK(CjguiPublishOwnedTextClipboardOnMain(board, token, plain) &&
        board.pasteboardItems.count == 1 &&
        [[board stringForType:NSPasteboardTypeString] isEqualToString:plain] &&
        [CjguiOwnedTextClipboardCurrentToken(board) isEqualToData:token],
        "same_item_has_private_token_and_exact_standard_text");

    CJGuiInternalSession *source = OwnedClipboardFixture(device, 551);
    CJGuiInternalSession *target = OwnedClipboardFixture(device, 552);
    CHECK(source && target && source.rendererSessionToken != target.rendererSessionToken,
        "two_separate_windows_have_actual_native_installations");
    if (!source || !target) {
        if (source) CjguiReleaseSession(source.rendererSessionToken);
        if (target) CjguiReleaseSession(target.rendererSessionToken);
        return;
    }
    const uint64_t session = target.rendererSessionToken;
    CJGuiInternalComposableSceneOverlay *o = target.composableSceneOverlay;
    NSString *initial = [o.inputProxy.string copy];
    CHECK(!CjguiTryOwnedTextClipboardPaste(o, board) && !target.pendingInteractions.count,
        "private_token_never_dispatches_without_target_opt_in");
    CHECK(cjgui_internal_renderer_enable_owned_text_clipboard(session, target.sessionGeneration,
        target.selectionReceiptTransferId + 1) == CJGUI_INTERNAL_RENDERER_SCENE_STALE, "wrong_install_cannot_opt_in");
    CHECK(cjgui_internal_renderer_enable_owned_text_clipboard(session, target.sessionGeneration,
        target.selectionReceiptTransferId) == 0, "target_opts_in_with_actual_A");
    CjguiInstalledRangeState *installed = target.installedRangeBasis;
    const uint64_t installedProjection = installed.installedProjectionVersion;
    const uint64_t installedScene = installed.candidate.installedSceneVersion;
    const uint64_t installedTransfer = installed.selectionTransferId;
    const uint64_t installedRevision = installed.selectionRevision;
    const NSRange installedSelection = o.inputProxy.selectedRange;
    const uint64_t nextScene = target.composableSceneVersion + 1;
    CHECK(installedProjection > 0 && o.activeProjectionVersion == installedProjection &&
        CjguiInputProxyIsFirstResponder(o) && !target.window.isVisible,
        "actual_installed_A_first_responder_on_hidden_window");
    CHECK(cjgui_internal_renderer_configure_composable_scene(session, nextScene,
        (uint32_t)target.view.composableNodes.count) == 0, "prepare_presentation_only_scene");
    for (CJGuiInternalComposableSceneNode *node in target.view.composableNodes) {
        CjguiInternalRendererComposableGeometry geometry = node.geometry;
        geometry.nodeId = node.node.nodeId;
        if (geometry.nodeId == installed.candidate.nodeId) geometry.translateX += 1.0;
        CHECK(cjgui_internal_renderer_set_composable_scene_geometry(session, nextScene, node.index,
            &geometry) == 0, "stage_same_identity_presentation_geometry");
    }
    CHECK(CjguiCommitComposableSceneOnMain(session) == 0, "accept_presentation_only_scene");
    [o setNodesFromProjection:target.view.composableNodes];
    CHECK(target.composableSceneVersion == nextScene && o.activeProjectionVersion == nextScene &&
        o.activeProjectionVersion != installedProjection && target.installedRangeBasis == installed &&
        installed.installedProjectionVersion == installedProjection && installed.selectionTransferId == installedTransfer &&
        installed.candidate.installedSceneVersion == installedScene && installed.selectionRevision == installedRevision &&
        NSEqualRanges(o.inputProxy.selectedRange, installedSelection) && [o.inputProxy.string isEqualToString:initial] &&
        CjguiInstalledRangeBasisMatchesActual(target, o) && CjguiInputProxyIsFirstResponder(o) && !target.window.isVisible,
        "live_projection_advanced_without_replacing_actual_A");
    CHECK([o.inputProxy readSelectionFromPasteboard:board] && target.pendingInteractions.count == 1 &&
        [o.inputProxy.string isEqualToString:initial], "real_paste_entry_queues_only_token_keeps_NSTextView");
    CjguiInternalRendererEvent event = {0};
    CHECK(cjgui_internal_renderer_pump_event(session, 0, &event) == 0 &&
        event.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_OWNED_TEXT_CLIPBOARD_PASTE &&
        event.dataTransferEventId > 0 && event.bindingEpoch == target.installedRangeBasis.candidate.bindingEpoch &&
        event.nodeId == target.installedRangeBasis.candidate.nodeId &&
        event.selectionStart == o.inputProxy.selectedRange.location &&
        event.selectionEnd == NSMaxRange(o.inputProxy.selectedRange) &&
        target.transfers.pumpedDeliveryOrdinal > 0 && target.transfers.pumpedSourceId == 552 &&
        target.transfers.pumpedExpectedOwnerVersion == 10 && !source.pendingInteractions.count,
        "dispatch_carries_target_owner_and_actual_selection_never_the_source_window");
    NSString *ownerIdentity = [NSString stringWithUTF8String:target.transfers.pumpedSourceIdentity];
    NSArray<NSString *> *fields = [ownerIdentity componentsSeparatedByString:@":"];
    uint64_t sidebandProjection = fields.count == 8 ? strtoull(fields[5].UTF8String, NULL, 10) : 0;
    fprintf(stderr, "CLIPBOARD_PROJECTION_EVIDENCE kind=%u event=%llu ordinal=%llu transfer=%llu live_scene=%llu "
        "live_projection=%llu receipt_scene=%llu receipt_projection=%llu event_scene=%llu sideband_projection=%llu "
        "native_revision=%llu first_responder=%d window_visible=%d raw_identity=[%s]\n",
        event.kind, (unsigned long long)event.dataTransferEventId,
        (unsigned long long)target.transfers.pumpedDeliveryOrdinal, (unsigned long long)installedTransfer,
        (unsigned long long)target.composableSceneVersion, (unsigned long long)o.activeProjectionVersion,
        (unsigned long long)installedScene, (unsigned long long)installedProjection,
        (unsigned long long)event.projectionVersion, (unsigned long long)sidebandProjection,
        (unsigned long long)installedRevision, CjguiInputProxyIsFirstResponder(o), target.window.isVisible,
        ownerIdentity.UTF8String);
    CHECK(fields.count == 8 && event.projectionVersion == installedScene &&
        strtoull(fields[2].UTF8String, NULL, 10) == installedTransfer && sidebandProjection == installedProjection,
        "kind57_sixth_sideband_uses_exact_actual_A_projection");
    uint8_t copied[sizeof(tokenValue) - 1] = {0};
    CHECK([target.transfers copyPumpedEvent:event.dataTransferEventId bytes:copied capacity:sizeof(copied)] == 0 &&
        !memcmp(copied, tokenValue, sizeof(copied)) && !*cjgui_internal_renderer_form_event_text(session),
        "only_the_original_delivery_can_read_small_token_no_form_text");

    // Writing the same bytes from somewhere else invalidates ownership.
    [board clearContents];
    NSPasteboardItem *foreign = [NSPasteboardItem new];
    CHECK([foreign setData:token forType:kCjguiOwnedTextClipboardType] && [board writeObjects:@[foreign]],
        "foreign_publication_has_same_bytes_new_change_count");
    CHECK(!CjguiOwnedTextClipboardCurrentToken(board) && !CjguiTryOwnedTextClipboardPaste(o, board) &&
        !target.pendingInteractions.count, "foreign_republish_never_reenters_token_route");
    CHECK(CjguiPublishOwnedTextClipboardOnMain(board, token, nil), "reestablish_fixture_publication");
    uint64_t oldTransfer = target.selectionReceiptTransferId;
    uint64_t oldRevision = target.selectionReceiptNativeRevision;
    uint64_t oldEventId = target.nextOwnedTextClipboardEventId;
    NSRange oldRange = o.inputProxy.selectedRange;
    [o.inputProxy setSelectedRange:NSMakeRange(0, 0)];
    NSRange movedRange = o.inputProxy.selectedRange;
    uint64_t movedRevision = o.installedRangeSelectionRevision;
    NSArray<CJGuiInternalQueuedInteraction *> *selectionQueue = [target.pendingInteractions copy];
    BOOL acceptedPath = CjguiTryOwnedTextClipboardPaste(o, board);
    NSArray<CJGuiInternalQueuedInteraction *> *afterPaste = [target.pendingInteractions copy];
    fprintf(stderr, "CLIPBOARD_STALE_SELECTION transfer=%llu receipt_revision=%llu actual_revision=%llu "
        "range_before=%lu:%lu range_now=%lu:%lu queue_before_paste=[%s] queue_after_paste=[%s] "
        "event_before=%llu event_after=%llu clipboard_claim_current=%d\n",
        (unsigned long long)oldTransfer, (unsigned long long)oldRevision, (unsigned long long)movedRevision,
        (unsigned long)oldRange.location, (unsigned long)NSMaxRange(oldRange),
        (unsigned long)movedRange.location, (unsigned long)NSMaxRange(movedRange),
        OwnedClipboardFixtureQueueKinds(selectionQueue).UTF8String,
        OwnedClipboardFixtureQueueKinds(afterPaste).UTF8String,
        (unsigned long long)oldEventId, (unsigned long long)target.nextOwnedTextClipboardEventId,
        CjguiOwnedTextClipboardCurrentToken(board) != nil);
    CHECK(oldTransfer > 0 && target.selectionReceiptTransferId == oldTransfer &&
        !NSEqualRanges(oldRange, movedRange) && target.selectionReceiptNativeRevision == oldRevision,
        "retired_native_choice_keeps_old_receipt_and_differs_from_actual_selection");
    BOOL selectionOnly = selectionQueue.count > 0;
    for (CJGuiInternalQueuedInteraction *raw in selectionQueue)
        selectionOnly &= raw.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
            raw.dataTransferEventId == 0;
    CHECK(selectionOnly, "native_range_change_enqueued_only_normal_selection_event");
    CHECK(acceptedPath && [afterPaste isEqualToArray:selectionQueue] &&
        target.nextOwnedTextClipboardEventId == oldEventId &&
        [CjguiOwnedTextClipboardCurrentToken(board) isEqualToData:token] &&
        [o.inputProxy.string isEqualToString:initial], "retired_native_selection_never_starts_an_owner_job");
    for (CJGuiInternalQueuedInteraction *raw in selectionQueue) {
        CHECK(cjgui_internal_renderer_pump_event(session, 0, &event) == 0 && event.kind == raw.kind &&
            event.nodeId == raw.nodeId && event.dataTransferEventId == 0,
            "original_selection_event_survives_owned_paste_refusal");
    }
    [board clearContents];
    CHECK([board setString:@"plain" forType:NSPasteboardTypeString] && !CjguiTryOwnedTextClipboardPaste(o, board),
        "system_plain_text_remains_on_original_path");
    CHECK(cjgui_internal_renderer_pump_event(session, 0, &event) == 0 && event.kind == 0 &&
        target.nextOwnedTextClipboardEventId == oldEventId, "token_is_not_reposted");
    CjguiReleaseSession(source.rendererSessionToken);
    CjguiReleaseSession(session);
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    ProductionFixtureWindowClass = OwnedClipboardFixtureWindow.class;
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) return 77;
    TestOwnedTextClipboard(device);
    return failures ? 1 : 0;
}}
