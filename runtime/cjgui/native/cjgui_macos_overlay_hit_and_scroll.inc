- (CJGuiInternalComposableSceneNode *)survivingScrollScopeForRemovedNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return nil;
    NSRect rect = CjguiComposableRect(node, self);
    if (NSIsEmptyRect(rect)) return nil;
    return [self scrollNodeContainingPoint:NSMakePoint(NSMidX(rect), NSMidY(rect))];
}

- (CJGuiInternalComposableSceneNode *)nodeAtPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacSceneNodeAtPoint(self.nodes, point);
}

- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacScenePrimaryDownNodeAtPoint(
        self.nodes, point, self.session.ownedTextSessionEnabled, self.window.isKeyWindow,
        self.session.composableSceneVersion);
}

- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point
    presentation:(CjguiMacPointerPresentationEvent *)origin {
    CJGuiInternalComposableSceneNode *current = [self primaryDownNodeAtPoint:point];
    CJGuiInternalSession *ctx = self.session;
    if (!origin || origin->eventKind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN ||
        !ctx.ownedTextSessionEnabled || !self.window.isKeyWindow || ctx.composableContextMenuGuardEnabled) return current;
    CjguiMacosPresentedScene frame = {0};
    CjguiMacPresentedHitScene *hitScene = nil;
    BOOL isHistorical = CjguiMacPresentedSceneForPointer(ctx.rendererSessionToken, *origin, &frame, &hitScene) &&
        frame.scene != ctx.composableSceneVersion;
    BOOL usedPresentedGeometry = NO;
    CJGuiInternalComposableSceneNode *resolved = current;
    if (isHistorical) {
        resolved = (CJGuiInternalComposableSceneNode *)CjguiMacResolvePresentedTextHit(
            hitScene, frame.scene, ctx.ownedTextSessionBindingEpoch, self.nodes, current, point, &usedPresentedGeometry);
    }
    if (resolved && resolved.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        CjguiComposableNodeCanCapturePointer(resolved)) {
        origin->primaryDownScene = usedPresentedGeometry ? frame.scene : ctx.composableSceneVersion;
    }
    if (isHistorical && getenv("CJGUI_OWNED_POINTER_TRACE")) {
        fprintf(stderr, "CJGUI_PRESENTED_POINTER_TARGET event_ns=%llu shown_scene=%llu accepted_scene=%llu "
            "candidate=%llu candidate_kind=%u candidate_semantic=%u resolved=%llu resolved_kind=%u "
            "target_scene=%llu reason=%s\n",
            (unsigned long long)origin->eventNanoseconds, (unsigned long long)frame.scene,
            (unsigned long long)ctx.composableSceneVersion, (unsigned long long)current.node.nodeId,
            current.node.nodeKind, current.node.semanticState, (unsigned long long)(resolved ? resolved.node.nodeId : 0),
            resolved ? resolved.node.nodeKind : 0, (unsigned long long)origin->primaryDownScene,
            usedPresentedGeometry ? "presented_target" : (current && !resolved ? "historical_text_target_unavailable" : "accepted_target"));
    }
    return resolved;
}

- (BOOL)focusCommittedNodeId:(uint64_t)nodeId {
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == nodeId && node.node.isInteractive != 0) {
            BOOL focused=[self focusNode:node enqueue:NO selection:NSMakeRange(NSNotFound,0)];
            CJGuiInternalComposableSceneNode *actual=[self activeFocusableNode];
            if (!focused || actual!=node) return NO;
            return (CjguiComposableNodeIsTextInput(node.node.nodeKind) ||
                    node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) ?
                CjguiInputProxyIsFirstResponder(self) : self.session.window.firstResponder==self;
        }
    }
    return NO;
}
- (CJGuiInternalComposableSceneNode *)scrollNodeContainingPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacSceneScrollNodeAtPoint(self.nodes, point);
}

- (void)routeScrollAtPoint:(NSPoint)point event:(NSEvent *)event {
    double deltaX = event.scrollingDeltaX;
    double deltaY = event.scrollingDeltaY;
    NSUInteger phase = event.phase;
    NSUInteger momentum = event.momentumPhase;
    if (!isfinite(deltaX) || !isfinite(deltaY) || fabs(deltaX) > 1000000.0 ||
        fabs(deltaY) > 1000000.0 || phase > 63 || momentum > 63) return;
    // A zero-ended/cancelled event carries lifecycle, not a scroll step. Keep
    // it in the same bounded accepted-identity FIFO for opted-in consumers.
    if (deltaX == 0.0 && deltaY == 0.0 && phase == 0 && momentum == 0) return;
    CJGuiInternalComposableSceneNode *scrollNode = [self scrollNodeContainingPoint:point];
    // Scalar, opt-in evidence for extreme wheel routing. The event's source
    // process is an observation, never a claim that this was physical input.
    // Bounds are from the same accepted node used by the routing decision.
    if (getenv("CJGUI_TRACE_POINTER_GEOMETRY") != NULL) {
        static uint32_t wheelTraceCount = 0;
        if (wheelTraceCount < 128) {
            wheelTraceCount += 1;
            NSRect nodeRect = scrollNode ? CjguiComposableRect(scrollNode, self) : NSZeroRect;
            NSRect clip = scrollNode ? CjguiComposableClipBounds(scrollNode) : NSZeroRect;
            NSRect frame = self.frame, bounds = self.bounds;
            NSRect content = self.session.window.contentView.bounds;
            CGEventRef cgEvent = event.CGEvent;
            int64_t sourcePid = cgEvent ? CGEventGetIntegerValueField(cgEvent, kCGEventSourceUnixProcessID) : -1;
            uint64_t threadId = UINT64_MAX;
            if (pthread_threadid_np(NULL, &threadId) != 0 || !threadId) threadId = UINT64_MAX;
            fprintf(stderr, "CJGUI_WHEEL_GEOMETRY mono_ns=%llu sample=%u session=%llu scene=%llu "
                "tid=%llu source_pid=%lld point=%.3f,%.3f delta=%.3f,%.3f precise=%u phase=%lu momentum=%lu "
                "node=%llu node_rect=%.3f,%.3f,%.3f,%.3f clip=%.3f,%.3f,%.3f,%.3f "
                "overlay_frame=%.3f,%.3f,%.3f,%.3f overlay_bounds=%.3f,%.3f,%.3f,%.3f "
                "content_bounds=%.3f,%.3f,%.3f,%.3f event_window=%ld target_window=%ld\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(), wheelTraceCount,
                (unsigned long long)self.session.rendererSessionToken,
                (unsigned long long)self.session.composableSceneVersion, (unsigned long long)threadId,
                (long long)sourcePid, point.x, point.y, deltaX, deltaY,
                event.hasPreciseScrollingDeltas ? 1u : 0u, (unsigned long)phase, (unsigned long)momentum,
                (unsigned long long)(scrollNode ? scrollNode.node.nodeId : 0),
                nodeRect.origin.x, nodeRect.origin.y, nodeRect.size.width, nodeRect.size.height,
                clip.origin.x, clip.origin.y, clip.size.width, clip.size.height,
                frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height,
                content.origin.x, content.origin.y, content.size.width, content.size.height,
                (long)event.windowNumber, (long)self.session.window.windowNumber);
        }
    }
    if (scrollNode) {
        // NSEvent.h: precise deltas already use logical points; non-precise
        // deltas retain their row/line unit. Do not invent a second momentum
        // engine or convert each tiny point sample into a whole row here.
        NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|%.17f|%.17f|%u|%lu|%lu",
            deltaX, deltaY, event.hasPreciseScrollingDeltas ? 1u : 0u,
            (unsigned long)phase, (unsigned long)momentum];
        (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL,
                                                scrollNode.index, payload, NSMakeRange(0, 0));
    }
}
