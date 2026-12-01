// AppKit drag-and-drop admission and private hover/drag lifecycle.

- (CJGuiInternalComposableDataTransferItem *)dataTransferItemForNode:(CJGuiInternalComposableSceneNode *)node
                                                                 role:(uint32_t)role {
    if (!node) return nil;
    return CjguiComposableDataTransferItemForNode(self.session, node.node.nodeId,
        node.node.resourceId, node.node.nodeKind, role);
}
- (CJGuiInternalComposableSceneNode *)dataTransferTargetAtPoint:(NSPoint)point
                                                       pasteboard:(NSPasteboard *)pasteboard {
    CJGuiInternalComposableSceneNode *node = [self nodeAtPoint:point];
    CJGuiInternalComposableDataTransferItem *item = [self dataTransferItemForNode:node
        role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET];
    if (!item || !pasteboard) return nil;
    if ([item.format isEqualToString:kCjguiLocalImageBatchFormat])
        return CjguiLocalImagePasteboardType(pasteboard) ? node : nil;
    NSPasteboardType directType = CjguiPasteboardTypeForDataTransferFormat(item.format);
    if (item.item.localPngFileAllowed && [item.format isEqualToString:@"image/png"] &&
        [pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL]]) return node;
    return directType && [pasteboard availableTypeFromArray:@[directType]] ? node : nil;
}
- (void)clearDataTransferHoverAtPoint:(NSPoint)point {
    if (self.dataTransferHoverNodeId == 0) return;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.dataTransferHoverNodeId &&
            node.node.resourceId == self.dataTransferHoverResourceId &&
            node.node.nodeKind == self.dataTransferHoverNodeKind) {
            (void)CjguiEnqueueComposablePointerInteraction(self.session,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_LEAVE, node, point);
            break;
        }
    }
    self.dataTransferHoverNodeId = 0; self.dataTransferHoverResourceId = -1;
    self.dataTransferHoverNodeKind = 0;
}
- (void)setDataTransferHoverTarget:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    if (node && self.dataTransferHoverNodeId == node.node.nodeId &&
        self.dataTransferHoverResourceId == node.node.resourceId &&
        self.dataTransferHoverNodeKind == node.node.nodeKind) return;
    [self clearDataTransferHoverAtPoint:point];
    if (!node) return;
    self.dataTransferHoverNodeId = node.node.nodeId;
    self.dataTransferHoverResourceId = node.node.resourceId;
    self.dataTransferHoverNodeKind = node.node.nodeKind;
    (void)CjguiEnqueueComposablePointerInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_ENTER, node, point);
}
- (BOOL)beginDataTransferDragForNode:(CJGuiInternalComposableSceneNode *)node event:(NSEvent *)event {
#ifdef CJGUI_INTERNAL_TESTING
    self.testDataTransferDragSessionBegan = NO;
#endif
    if (self.dataTransferDragSessionActive) return NO;
    NSEvent *mouseDownEvent = self.dataTransferSourceMouseDownEvent;
    if (!mouseDownEvent || mouseDownEvent.type != NSEventTypeLeftMouseDown) return NO;
    CJGuiInternalComposableDataTransferItem *item = [self dataTransferItemForNode:node
        role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE];
    if (!item || !event) return NO;
    NSData *payload = [item.format isEqualToString:@"image/png"]
        ? item.binaryPayload : [item.payload dataUsingEncoding:NSUTF8StringEncoding];
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    if (!payload || payload.length > item.item.maximumPayloadBytes || !type) return NO;
    if (CjguiDataTransferTraceEnabled()) {
        NSPoint local = [self convertPoint:event.locationInWindow fromView:nil];
        NSPoint screen = NSEvent.mouseLocation;
        NSLog(@"cjgui: transfer source begin window=%ld node=%llu local=%.1f,%.1f event_window=%.1f,%.1f screen=%.1f,%.1f type=%@ bytes=%lu",
              (long)(self.window ? self.window.windowNumber : 0), (unsigned long long)node.node.nodeId,
              local.x, local.y, event.locationInWindow.x, event.locationInWindow.y, screen.x, screen.y, type,
              (unsigned long)payload.length);
    }
    NSPasteboardItem *pasteboardItem = [[NSPasteboardItem alloc] init];
    if (!pasteboardItem) return NO;
    [pasteboardItem setData:payload forType:type];
    NSData *metadata = CjguiDataTransferSourceMetadata(item);
    if (metadata) [pasteboardItem setData:metadata forType:kCjguiDataTransferSourceMetadataType];
    NSDraggingItem *draggingItem = [[NSDraggingItem alloc] initWithPasteboardWriter:pasteboardItem];
    NSRect frame = CjguiComposableRect(node, self);
    NSImage *preview = [[NSImage alloc] initWithSize:frame.size];
    [preview lockFocus];
    [[NSColor colorWithCalibratedWhite:0.82 alpha:0.82] setFill];
    NSRectFill(NSMakeRect(0, 0, frame.size.width, frame.size.height));
    [preview unlockFocus];
    [draggingItem setDraggingFrame:frame contents:preview];
    [self cancelPressAtPoint:NSMakePoint(self.pressedX, self.pressedY)];
    [self clearPressRouting];
    self.dataTransferDragSessionActive = YES;
    gCjguiActiveDataTransferDragSessions += 1;
    BOOL began = [self beginDraggingSessionWithItems:@[draggingItem] event:mouseDownEvent source:self] != nil;
    if (!began) {
        self.dataTransferDragSessionActive = NO;
        gCjguiActiveDataTransferDragSessions -= 1;
    }
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer source session window=%ld began=%@", (long)(self.window ? self.window.windowNumber : 0),
              began ? @"true" : @"false");
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.testDataTransferDragSessionBegan = began;
#endif
    return began;
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session; (void)context;
    return NSDragOperationCopy;
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint
               operation:(NSDragOperation)operation {
    if (self.dataTransferDragSessionActive) {
        self.dataTransferDragSessionActive = NO;
        if (gCjguiActiveDataTransferDragSessions > 0) gCjguiActiveDataTransferDragSessions -= 1;
    }
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer source ended window=%ld screen=%.1f,%.1f operation=%lu session=%@",
              (long)(self.window ? self.window.windowNumber : 0), screenPoint.x, screenPoint.y,
              (unsigned long)operation, session);
    }
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSPoint point = [self convertPoint:sender.draggingLocation fromView:nil];
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target entered window=%ld drag_window=%.1f,%.1f local=%.1f,%.1f types=%@",
              (long)(self.window ? self.window.windowNumber : 0), sender.draggingLocation.x, sender.draggingLocation.y,
              point.x, point.y, sender.draggingPasteboard.types);
    }
    CJGuiInternalComposableSceneNode *target = [self dataTransferTargetAtPoint:point
        pasteboard:sender.draggingPasteboard];
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target entered-result window=%ld node=%@", (long)(self.window ? self.window.windowNumber : 0),
              target ? @(target.node.nodeId) : @"none");
    }
    [self setDataTransferHoverTarget:target atPoint:point];
    return target ? NSDragOperationCopy : NSDragOperationNone;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    return [self draggingEntered:sender];
}
- (void)draggingExited:(nullable id<NSDraggingInfo>)sender {
    NSPoint point = sender ? [self convertPoint:sender.draggingLocation fromView:nil] : NSZeroPoint;
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target exited window=%ld local=%.1f,%.1f sender=%@",
              (long)(self.window ? self.window.windowNumber : 0), point.x, point.y, sender ? @"present" : @"nil");
    }
    [self clearDataTransferHoverAtPoint:point];
}
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    NSPoint point = [self convertPoint:sender.draggingLocation fromView:nil];
    CJGuiInternalComposableSceneNode *target = [self dataTransferTargetAtPoint:point pasteboard:sender.draggingPasteboard];
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target prepare window=%ld local=%.1f,%.1f node=%@",
              (long)(self.window ? self.window.windowNumber : 0), point.x, point.y,
              target ? @(target.node.nodeId) : @"none");
    }
    return target != nil;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSPoint point = [self convertPoint:sender.draggingLocation fromView:nil];
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target perform window=%ld drag_window=%.1f,%.1f local=%.1f,%.1f types=%@",
              (long)(self.window ? self.window.windowNumber : 0), sender.draggingLocation.x, sender.draggingLocation.y,
              point.x, point.y, sender.draggingPasteboard.types);
    }
    CJGuiInternalComposableSceneNode *target = [self dataTransferTargetAtPoint:point
        pasteboard:sender.draggingPasteboard];
    CJGuiInternalComposableDataTransferItem *item = [self dataTransferItemForNode:target
        role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET];
    uint32_t offset16 = UINT32_MAX;
    if ([item.format isEqualToString:kCjguiLocalImageBatchFormat] &&
        target.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
        if (self.inputProxy.hasMarkedText || self.pointerCaptureActive) {
            [self clearDataTransferHoverAtPoint:point];
            return NO;
        }
        uint64_t meta[8] = {0};
        double rect[4] = {0};
        CjguiInternalRendererStatus hit = cjgui_internal_renderer_text_position_v1(
            self.session.rendererSessionToken, target.node.nodeId, target.node.projectionVersion,
            1, 0, 2, 0, 0, 0, point.x, point.y, meta, rect);
        if (hit != CJGUI_INTERNAL_RENDERER_OK || meta[6] >= UINT32_MAX) {
            [self clearDataTransferHoverAtPoint:point];
            return NO;
        }
        offset16 = (uint32_t)meta[6];
    }
    CjguiInternalRendererStatus status = CjguiReadComposableDataTransferItemAtPoint(self.session, item,
        sender.draggingPasteboard, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_DROP, offset16);
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: transfer target perform-result window=%ld node=%@ status=%d",
              (long)(self.window ? self.window.windowNumber : 0), target ? @(target.node.nodeId) : @"none", status);
    }
    [self clearDataTransferHoverAtPoint:point];
    return status == CJGUI_INTERNAL_RENDERER_OK;
}
