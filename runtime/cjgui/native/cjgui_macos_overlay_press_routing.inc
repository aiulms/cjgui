// Pointer capture and button hover/press dispatch.

- (void)clearDraggingSelection {
    [self stopDragEdgeScroll];
    if (getenv("CJGUI_DRAG_EDGE_TRACE") && self.draggingNodeId != 0)
        fprintf(stderr, "CJGUI_DRAG_CLEAR site=clear_fn dragging=%llu\n",
            (unsigned long long)self.draggingNodeId);
    self.installedSourcePointerDown = nil;
    self.draggingNodeId = 0; self.draggingNodeResourceId = -1;
    self.draggingProjectionVersion = 0; self.draggingNodeKind = 0; self.draggingAnchor = 0;
}
- (void)cancelPointerCapture {
    [self stopDragEdgeScroll];
    self.pointerCaptureContinuation = nil;
    self.pointerCaptureActive = NO;
    self.pointerCaptureNodeId = 0;
    self.pointerCaptureResourceId = -1;
    self.pointerCaptureNodeKind = 0;
    self.pointerCaptureGestureEpoch = 0;
    self.pointerCaptureOriginNodeId = 0;
    self.pointerCaptureOriginResourceId = -1;
    self.pointerCaptureOriginNodeKind = 0;
    self.pointerCaptureOriginProjectionVersion = 0;
    self.pointerCaptureHasContinued = NO;
    self.pointerCaptureX = 0.0;
    self.pointerCaptureY = 0.0;
}

- (void)tracePointerCaptureCancellation:(NSString *)origin {
    if (getenv("CJGUI_DRAG_EDGE_TRACE") && self.pointerCaptureActive)
        fprintf(stderr, "CJGUI_POINTER_CAPTURE_CANCEL_ORIGIN mono_ns=%llu origin=%s gesture=%llu "
            "edge_phase=%u key_window=%d app_active=%d window=%ld\n",
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), origin.UTF8String,
            (unsigned long long)self.pointerCaptureGestureEpoch, self.dragEdgeScrollPhase,
            self.window.isKeyWindow ? 1 : 0, NSApp.isActive ? 1 : 0, (long)self.window.windowNumber);
    if (getenv("CJGUI_TRACE_POINTER_FOCUS_LOSS") && self.pointerCaptureActive) {
        enum { kRecordCapacity = 32 };
        // The window lifecycle call sites run on AppKit's main thread. Keep
        // only scalar gesture/window identities; never allocate a history log.
        static struct {
            uint64_t gesture;
            NSInteger windowNumber;
            uint8_t reasons;
        } records[kRecordCapacity];
        static uint32_t recordCount = 0;
        NSString *reason = origin ?: @"unknown";
        uint8_t reasonBit = [reason isEqualToString:@"window_resign"] ? 1u :
            ([reason isEqualToString:@"platform_loss"] ? 2u : 4u);
        uint64_t gesture = self.pointerCaptureGestureEpoch;
        NSInteger windowNumber = self.window.windowNumber;
        NSInteger slot = NSNotFound;
        for (uint32_t i = 0; i < recordCount; ++i) {
            if (records[i].gesture == gesture && records[i].windowNumber == windowNumber) {
                slot = (NSInteger)i;
                break;
            }
        }
        if (slot == NSNotFound && recordCount < kRecordCapacity) {
            slot = (NSInteger)recordCount++;
            records[slot].gesture = gesture;
            records[slot].windowNumber = windowNumber;
            records[slot].reasons = 0;
        }
        if (slot != NSNotFound && (records[slot].reasons & reasonBit) == 0) {
            records[slot].reasons |= reasonBit;
            fprintf(stderr, "CJGUI_POINTER_FOCUS_LOSS mono_ns=%llu phase=%s session=%llu gesture=%llu "
                "edge_phase=%u key_window=%d app_active=%d window=%ld key_window_number=%ld "
                "main_window_number=%ld origin_mouse_buttons=%llu pressed_mouse_buttons=%llu\n",
                (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), reason.UTF8String,
                (unsigned long long)self.session.rendererSessionToken,
                (unsigned long long)gesture, self.dragEdgeScrollPhase,
                self.window.isKeyWindow ? 1 : 0, NSApp.isActive ? 1 : 0,
                (long)windowNumber, (long)NSApp.keyWindow.windowNumber,
                (long)NSApp.mainWindow.windowNumber,
                (unsigned long long)self.pointerCaptureOriginMouseButtons,
                (unsigned long long)NSEvent.pressedMouseButtons);
        }
    }
}

- (void)cancelPointerCaptureForPlatformLoss {
    [self tracePointerCaptureCancellation:@"platform_loss"];
    [self stopDragEdgeScroll];
    if (self.pointerCaptureActive) {
        [self endPointerCaptureAtPoint:NSMakePoint(self.pointerCaptureX, self.pointerCaptureY) cancelled:YES];
    }
    [self cancelPressForPlatformLoss];
}

- (CJGuiInternalComposableSceneNode *)capturedPointerNode {
    if (!self.pointerCaptureActive || self.pointerCaptureNodeId == 0) return nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.pointerCaptureNodeId &&
            candidate.node.resourceId == self.pointerCaptureResourceId &&
            candidate.node.nodeKind == self.pointerCaptureNodeKind &&
            CjguiComposableNodeCanCapturePointer(candidate)) {
            return candidate;
        }
    }
    return nil;
}
- (CJGuiInternalComposableSceneNode *)hoveredPressableNode {
    if (self.hoveredNodeId == 0) return nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.hoveredNodeId &&
            candidate.node.resourceId == self.hoveredResourceId &&
            candidate.node.nodeKind == self.hoveredNodeKind && candidate.node.isInteractive != 0 &&
            candidate.node.isReadOnly == 0 && CjguiComposableNodeIsPressable(candidate.node.nodeKind)) return candidate;
    }
    return nil;
}
- (CJGuiInternalComposableSceneNode *)pressedPressableNode {
    if (self.pressedNodeId == 0) return nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.pressedNodeId &&
            candidate.node.resourceId == self.pressedResourceId &&
            candidate.node.nodeKind == self.pressedNodeKind && candidate.node.isInteractive != 0 &&
            candidate.node.isReadOnly == 0 &&
            (candidate.semanticBindingKey == self.pressedRoutingNode.semanticBindingKey ||
             [candidate.semanticBindingKey isEqualToString:self.pressedRoutingNode.semanticBindingKey]) &&
            CjguiComposableNodeIsPressable(candidate.node.nodeKind)) return candidate;
    }
    return nil;
}
- (void)clearPressRouting {
    self.pressedNodeId = 0; self.pressedResourceId = -1; self.pressedNodeKind = 0;
    self.pressedSequence = 0; self.pressedRoutingNode = nil;
    self.pressedCancelled = NO; self.pressedX = 0.0; self.pressedY = 0.0;
    self.dataTransferSourceMouseDownEvent = nil;
}
- (void)clearHoverAtPoint:(NSPoint)point {
    CJGuiInternalComposableSceneNode *previous = [self hoveredPressableNode];
    self.hoveredNodeId = 0; self.hoveredResourceId = -1; self.hoveredNodeKind = 0;
    if (previous) (void)CjguiEnqueueComposablePointerInteraction(
        self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_LEAVE, previous, point);
}
- (void)updateHoverAtPoint:(NSPoint)point {
    CJGuiInternalComposableSceneNode *next = [self nodeAtPoint:point];
    if (!next || !CjguiComposableNodeIsPressable(next.node.nodeKind) || next.node.isInteractive == 0 ||
        next.node.isReadOnly != 0) next = nil;
    CJGuiInternalComposableSceneNode *previous = [self hoveredPressableNode];
    if (previous && next && previous.node.nodeId == next.node.nodeId &&
        previous.node.resourceId == next.node.resourceId && previous.node.nodeKind == next.node.nodeKind) return;
    [self clearHoverAtPoint:point];
    if (next) {
        self.hoveredNodeId = next.node.nodeId; self.hoveredResourceId = next.node.resourceId;
        self.hoveredNodeKind = next.node.nodeKind;
        (void)CjguiEnqueueComposablePointerInteraction(
            self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_ENTER, next, point);
    }
}
- (void)beginPressForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    if (!node || node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        !CjguiComposableNodeIsPressable(node.node.nodeKind)) return;
    if (self.pressedNodeId != 0) [self cancelPressAtPoint:NSMakePoint(self.pressedX, self.pressedY)];
    [self clearPressRouting];
    if (self.session.nextPointerGestureEpoch == UINT64_MAX) return;
    uint64_t sequence=self.session.nextPointerGestureEpoch+1;
    CjguiCommandTextContext *preFocus = self.session.commandTextContext;
    BOOL originalDownCaptured = self.session.commandPreFocusDownEvent == NSApp.currentEvent &&
        self.session.commandPreFocusDownEvent != nil && preFocus.valid && preFocus.capturingFocus &&
        preFocus.window == self.window && preFocus.pressSequence == sequence &&
        preFocus.origin.targetNodeId == node.node.nodeId &&
        preFocus.origin.targetResourceId == node.node.resourceId &&
        preFocus.origin.targetNodeKind == node.node.nodeKind;
    if (!originalDownCaptured) CjguiCaptureButtonCommandContext(self.session,node,sequence);
    [self focusNode:node enqueue:YES];
    self.session.commandTextContext.capturingFocus=NO;
    self.pressedSequence = ++self.session.nextPointerGestureEpoch;
    self.pressedRoutingNode = node;
    self.pressedNodeId = node.node.nodeId; self.pressedResourceId = node.node.resourceId;
    self.pressedNodeKind = node.node.nodeKind; self.pressedX = point.x; self.pressedY = point.y;
    if (!CjguiEnqueueComposableCapturedPointerInteraction(
        self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN, node, point,
        self.pressedSequence)) {
        [self clearPressRouting];
    } else if (self.session.physicalProducerDepth==1) {
        self.session.physicalProducerTerminal=self.session.pendingInteractions.lastObject;
    }
}
- (void)cancelPressAtPoint:(NSPoint)point {
    CJGuiInternalComposableSceneNode *node = self.pressedRoutingNode;
    if (!node) { [self clearPressRouting]; return; }
    if (self.pressedCancelled) return;
    self.pressedCancelled = YES; self.pressedX = point.x; self.pressedY = point.y;
    CjguiRetireCommandTextContext(self.session,"press_cancelled");
    (void)CjguiEnqueueComposableCapturedPointerInteraction(
        self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL, node, point,
        self.pressedSequence);
}
- (void)completePressAtPoint:(NSPoint)point {
    [self completePressAtPoint:point originalUp:nil];
}

- (void)completePressAtPoint:(NSPoint)point originalUp:(NSEvent *)originalUp {
    CJGuiInternalComposableSceneNode *pressed = [self pressedPressableNode];
    if (!pressed) {
        [self cancelPressAtPoint:point];
        [self clearPressRouting]; return;
    }
    uint64_t sequence = self.pressedSequence;
    CJGuiInternalComposableSceneNode *pressedAtDown = self.pressedRoutingNode;
    CJGuiInternalComposableSceneNode *hit = [self nodeAtPoint:point];
    BOOL activates = !self.pressedCancelled && hit && hit.node.nodeId == pressed.node.nodeId &&
        hit.node.resourceId == pressed.node.resourceId && hit.node.nodeKind == pressed.node.nodeKind;
    self.pressedX = point.x; self.pressedY = point.y;
    BOOL terminalQueued = CjguiEnqueueComposableCapturedPointerInteraction(
        self.session, activates ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END :
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL,
        self.pressedRoutingNode, point, sequence);
    CjguiCommandTextContext *command=self.session.commandTextContext;
    if (activates && terminalQueued && command.valid && command.pressSequence==sequence)
        command.activated=YES;
    else CjguiRetireCommandTextContext(self.session,"press_not_activated");
    [self clearPressRouting];
    if (!activates || !terminalQueued || sequence == 0) return;
    if (pressed.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *next = [pressed.value isEqualToString:@"true"] ? @"false" : @"true";
        if (!CjguiEnqueueComposableInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, pressed.index, next, NSMakeRange(0, 0))) return;
        self.session.pendingInteractions.lastObject.bindingEpoch = sequence;
        CjguiStampPointerModifiersOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, pressed.index);
        CjguiStampPointerPositionOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, pressed.index, point);
    } else {
        if (!CjguiEnqueueComposableInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, pressed.index, @"", NSMakeRange(0, 0))) return;
        [[self ensureAccessibilityProjection] noteDirectPopupActivationForNode:pressed];
        self.session.pendingInteractions.lastObject.bindingEpoch = sequence;
        if (command.valid && command.activated && command.pressSequence==sequence) {
            CJGuiInternalQueuedInteraction *queued=self.session.pendingInteractions.lastObject;
            queued.commandSource=command.origin;queued.commandFocusScope=command.focusScope;
            queued.commandTextContext=command;queued.commandSourceWasKeyWindow=command.wasKeyWindow;
            queued.commandCaretSource=command.source;
            command.originalActivation=queued;
        }
        CjguiStampPointerModifiersOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, pressed.index);
        CjguiStampPointerPositionOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, pressed.index, point);
        if (originalUp)
            CjguiArmContextMenuReturn(self.session, originalUp, point, pressed, pressedAtDown,
                self.session.pendingInteractions.lastObject);
    }
}
- (void)cancelPressForPlatformLoss {
    if (self.pressedNodeId != 0) [self cancelPressAtPoint:NSMakePoint(self.pressedX, self.pressedY)];
    [self clearPressRouting];
}
