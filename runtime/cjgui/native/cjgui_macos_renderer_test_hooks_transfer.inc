// Included from cjgui_internal_renderer.m after the form-event enqueue seam and before cjgui_macos_owner_pump_tickets.inc; pasteboard, drag and composable data-transfer test entry points under CJGUI_INTERNAL_TESTING.
#ifdef CJGUI_INTERNAL_TESTING
// This synthetic info object exists only to enter the production AppKit
// destination callbacks deterministically. It deliberately implements the
// two NSDraggingInfo facts the overlay reads; it is not an alternate transfer
// path and never crosses the public/Cangjie boundary.
@interface CjguiInternalTestDraggingInfo : NSObject
@property(nonatomic, assign) NSPoint location;
@property(nonatomic, strong) NSPasteboard *pasteboard;
@end

@implementation CjguiInternalTestDraggingInfo
- (NSPoint)draggingLocation { return self.location; }
- (NSPasteboard *)draggingPasteboard { return self.pasteboard; }
@end

static NSArray<NSPasteboardItem *> *CjguiCopyPasteboardItems(NSPasteboard *pasteboard) {
    NSMutableArray<NSPasteboardItem *> *saved = [NSMutableArray array];
    for (NSPasteboardItem *item in pasteboard.pasteboardItems ?: @[]) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        [saved addObject:copy];
    }
    return saved;
}

static void CjguiConditionallyRestorePasteboard(NSPasteboard *pasteboard,
                                                 NSArray<NSPasteboardItem *> *saved,
                                                 NSInteger expectedChangeCount) {
    // Do not overwrite a newer external clipboard write while this tiny test
    // seam was running. Ordinary production transfers never restore it.
    if (pasteboard.changeCount != expectedChangeCount) return;
    [pasteboard clearContents];
    if (saved.count > 0) [pasteboard writeObjects:saved];
}

static CJGuiInternalComposableDataTransferItem *CjguiTestDataTransferItem(
    CJGuiInternalSession *ctx, uint64_t nodeId, uint32_t role) {
    if (!ctx) return nil;
    for (CJGuiInternalComposableDataTransferItem *item in ctx.composableDataTransferItems) {
        if (item.item.nodeId == nodeId && item.item.role == role &&
            item.item.projectionVersion == ctx.composableSceneVersion) return item;
    }
    return nil;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_hold_next_file_read(uint64_t session) {
    if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? [ctx.transfers holdNextReadAfterFirstChunk:NO] : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_hold_next_file_after_first_read(uint64_t session) {
    if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? [ctx.transfers holdNextReadAfterFirstChunk:YES] : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_wait_file_read_entered(uint64_t session) {
    if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? [ctx.transfers waitForHeldRead] : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_release_file_read(uint64_t session) {
    if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? [ctx.transfers releaseHeldRead] : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_composable_file_transfer(
    uint64_t session, uint64_t targetNodeId, const char *path, uint8_t asDrop) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = cjgui_internal_renderer_test_composable_file_transfer(session, targetNodeId, path, asDrop);
        });
        return result;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableDataTransferItem *target = CjguiTestDataTransferItem(
        ctx, targetNodeId, CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET);
    NSString *nativePath = path ? [NSString stringWithUTF8String:path] : nil;
    if (!ctx || !target || !target.item.localPngFileAllowed || !nativePath) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSURL *url = [NSURL fileURLWithPath:nativePath];
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
    if (!url || !board || !item || ![item setString:url.absoluteString forType:NSPasteboardTypeFileURL] ||
        ![board clearContents]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (asDrop == 3) {
        // A single Finder-like item can advertise both representations.
        // The declared local-file source must win exactly once.
        NSData *alternate = [@"not-a-png" dataUsingEncoding:NSUTF8StringEncoding];
        if (![item setData:alternate forType:NSPasteboardTypePNG])
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSArray<NSPasteboardItem *> *items = @[item];
    if (asDrop == 2) {
        NSPasteboardItem *second = [[NSPasteboardItem alloc] init];
        [second setString:url.absoluteString forType:NSPasteboardTypeFileURL];
        items = @[item, second];
    }
    if (![board writeObjects:items]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (asDrop != 1) return CjguiReadComposableDataTransferItem(ctx, target, board,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE);
    CJGuiInternalComposableSceneNode *node = nil;
    for (CJGuiInternalComposableSceneNode *candidate in ctx.composableNodes) {
        if (candidate.node.nodeId == targetNodeId && candidate.node.resourceId == target.item.resourceId &&
            candidate.node.nodeKind == target.item.nodeKind) { node = candidate; break; }
    }
    if (!node || !ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    CjguiInternalTestDraggingInfo *info = [[CjguiInternalTestDraggingInfo alloc] init];
    NSRect rect = CjguiComposableRect(node, ctx.composableSceneOverlay);
    info.location = [ctx.composableSceneOverlay convertPoint:NSMakePoint(NSMidX(rect), NSMidY(rect)) toView:nil];
    info.pasteboard = board;
    if ([ctx.composableSceneOverlay draggingEntered:info] != NSDragOperationCopy ||
        ![ctx.composableSceneOverlay prepareForDragOperation:info] ||
        ![ctx.composableSceneOverlay performDragOperation:info]) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_copy(uint64_t session, uint64_t sourceNodeId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_copy(session, sourceNodeId);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableDataTransferItem *item = CjguiTestDataTransferItem(
        ctx, sourceNodeId, CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE);
    if (!item) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    NSArray<NSPasteboardItem *> *saved = CjguiCopyPasteboardItems(pasteboard);
    CjguiInternalRendererStatus status = CjguiCopyComposableDataTransferItem(ctx, item);
    NSInteger expectedChangeCount = pasteboard.changeCount;
    NSData *copied = [pasteboard dataForType:CjguiPasteboardTypeForDataTransferFormat(item.format)];
    BOOL matches = copied && [copied isEqualToData:[item.payload dataUsingEncoding:NSUTF8StringEncoding]];
    CjguiConditionallyRestorePasteboard(pasteboard, saved, expectedChangeCount);
    return status == CJGUI_INTERNAL_RENDERER_OK && matches ? status : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_paste(uint64_t session, uint64_t targetNodeId,
                                                             const char *externalPayload) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_paste(session, targetNodeId, externalPayload);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableDataTransferItem *item = CjguiTestDataTransferItem(
        ctx, targetNodeId, CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET);
    NSString *payload = externalPayload ? [NSString stringWithUTF8String:externalPayload] : nil;
    if (!item) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    if (!payload) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    NSArray<NSPasteboardItem *> *saved = CjguiCopyPasteboardItems(pasteboard);
    NSPasteboardItem *externalItem = [[NSPasteboardItem alloc] init];
    NSData *payloadData = [payload dataUsingEncoding:NSUTF8StringEncoding];
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (externalItem && payloadData && type) {
        [externalItem setData:payloadData forType:type];
    }
    if (externalItem && payloadData && type && [pasteboard clearContents] && [pasteboard writeObjects:@[externalItem]]) {
        NSInteger expectedChangeCount = pasteboard.changeCount;
        status = CjguiReadComposableDataTransferItem(ctx, item, pasteboard,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE);
        CjguiConditionallyRestorePasteboard(pasteboard, saved, expectedChangeCount);
    } else {
        CjguiConditionallyRestorePasteboard(pasteboard, saved, pasteboard.changeCount);
    }
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_drop(uint64_t session, uint64_t targetNodeId,
                                                            const char *externalPayload) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_drop(session, targetNodeId,
                                                                                  externalPayload);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableDataTransferItem *item = CjguiTestDataTransferItem(
        ctx, targetNodeId, CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET);
    NSString *payload = externalPayload ? [NSString stringWithUTF8String:externalPayload] : nil;
    if (!ctx || !ctx.composableSceneOverlay || !item) {
        return ctx ? CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!payload) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    NSData *payloadData = [payload dataUsingEncoding:NSUTF8StringEncoding];
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    if (!payloadData || payloadData.length > item.item.maximumPayloadBytes || !type) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target = nil;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId == item.item.nodeId && node.node.resourceId == item.item.resourceId &&
            node.node.nodeKind == item.item.nodeKind) {
            target = node;
            break;
        }
    }
    if (!target) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    NSPasteboardItem *pasteboardItem = [[NSPasteboardItem alloc] init];
    if (!pasteboard || !pasteboardItem || ![pasteboard clearContents]) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [pasteboardItem setData:payloadData forType:type];
    if (![pasteboard writeObjects:@[pasteboardItem]]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSRect targetRect = CjguiComposableRect(target, overlay);
    NSPoint localPoint = NSMakePoint(NSMidX(targetRect), NSMidY(targetRect));
    CjguiInternalTestDraggingInfo *info = [[CjguiInternalTestDraggingInfo alloc] init];
    info.location = [overlay convertPoint:localPoint toView:nil];
    info.pasteboard = pasteboard;
    id<NSDraggingInfo> draggingInfo = (id<NSDraggingInfo>)info;
    if ([overlay draggingEntered:draggingInfo] != NSDragOperationCopy ||
        ![overlay prepareForDragOperation:draggingInfo] ||
        ![overlay performDragOperation:draggingInfo]) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_trace_composable_data_transfer_drag(
    uint64_t session, float sourceX, float sourceY, float dragX, float dragY, uint32_t *outTrace) {
    if (!outTrace) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outTrace = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_trace_composable_data_transfer_drag(
                session, sourceX, sourceY, dragX, dragY, outTrace);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window || !isfinite(sourceX) || !isfinite(sourceY) ||
        !isfinite(dragX) || !isfinite(dragY)) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSPoint sourcePoint = NSMakePoint(sourceX, sourceY);
    NSPoint dragPoint = NSMakePoint(dragX, dragY);
    CJGuiInternalComposableSceneNode *source = [overlay nodeAtPoint:sourcePoint];
    if (!source) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outTrace |= 1u;
    // `NSEvent.locationInWindow` uses window coordinates, whereas this
    // flipped composable overlay uses top-left layout coordinates.
    NSPoint downLocation = [overlay convertPoint:sourcePoint toView:nil];
    NSPoint dragLocation = [overlay convertPoint:dragPoint toView:nil];
    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                        location:downLocation modifierFlags:0 timestamp:0.0
                                   windowNumber:ctx.window.windowNumber context:nil eventNumber:1
                                     clickCount:1 pressure:1.0];
    NSEvent *drag = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
                                        location:dragLocation modifierFlags:0 timestamp:0.01
                                   windowNumber:ctx.window.windowNumber context:nil eventNumber:1
                                     clickCount:1 pressure:1.0];
    if (!down || !drag) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [overlay mouseDown:down];
    if (overlay.pressedNodeId != source.node.nodeId ||
        overlay.pressedResourceId != source.node.resourceId ||
        overlay.pressedNodeKind != source.node.nodeKind) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outTrace |= 2u;
    if (![overlay dataTransferItemForNode:source role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE] ||
        hypot(dragPoint.x - sourcePoint.x, dragPoint.y - sourcePoint.y) < 3.0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outTrace |= 4u;
    overlay.testDataTransferDragSessionBegan = NO;
    [overlay mouseDragged:drag];
    if (overlay.testDataTransferDragSessionBegan) *outTrace |= 8u;
    if (!overlay.testDataTransferDragSessionBegan && overlay.pressedNodeId != 0) {
        [overlay cancelPressAtPoint:dragPoint];
        [overlay clearPressRouting];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_hover_target(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_hover_target(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target = nil;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if ([overlay dataTransferItemForNode:node role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET]) {
            target = node;
            break;
        }
    }
    if (!target) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    NSRect bounds = CjguiComposableRect(target, overlay);
    NSPoint point = NSMakePoint(NSMidX(bounds), NSMidY(bounds));
    [overlay setDataTransferHoverTarget:target atPoint:point];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_hover_cleared(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_hover_cleared(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    return overlay.dataTransferHoverNodeId == 0 && overlay.dataTransferHoverResourceId == -1 &&
        overlay.dataTransferHoverNodeKind == 0 ? CJGUI_INTERNAL_RENDERER_OK :
        CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_cancel(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_data_transfer_cancel(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiInternalRendererStatus status =
        cjgui_internal_renderer_test_composable_data_transfer_hover_target(session);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    // Cancellation enters the same production callback as AppKit. It emits
    // only a paired hover leave; it never reads a pasteboard or queues an
    // owner-facing PASTE/DROP event.
    [ctx.composableSceneOverlay draggingExited:nil];
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif
