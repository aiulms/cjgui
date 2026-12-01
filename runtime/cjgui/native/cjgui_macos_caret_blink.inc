// Caret paint clock. The accepted caret rectangle stays available independently.

- (uint64_t)caretBlinkNowMicros {
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testCaretBlinkClockActive) return self.testCaretBlinkNowMicros;
#endif
    return CjguiCaretBlinkClockMicros();
}

#ifdef CJGUI_INTERNAL_TESTING
- (void)testLogCaretBlinkSnapshot:(NSString *)tag focusResult:(int32_t)focusResult {
    const char *enabled = getenv("CJGUI_TEST_CARET_BLINK_DIAGNOSTICS");
    if (!enabled || strcmp(enabled, "1") != 0) return;
    CJGuiInternalSession *session = self.session;
    CJGuiInternalMetalView *view = session.view;
    CJGuiInternalComposableSceneNode *overlayNode = nil;
    CJGuiInternalComposableSceneNode *viewNode = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId) { overlayNode = node; break; }
    }
    for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
        if (node.node.nodeId == self.activeNodeId) { viewNode = node; break; }
    }
    NSRange selected = self.inputProxy.selectedRange;
    CJGuiInternalComposableSceneNode *target = [self caretBlinkTarget];
    BOOL overlayMatches = overlayNode && overlayNode.index == self.activeNodeIndex &&
        overlayNode.node.resourceId == self.activeNodeResourceId &&
        overlayNode.node.nodeKind == self.activeNodeKind &&
        overlayNode.node.projectionVersion == self.activeProjectionVersion;
    BOOL viewMatches = viewNode && overlayNode == viewNode;
    NSLog(@"cjgui: caret blink snapshot tag=%@ focus_result=%d key=%d visible=%d mini=%d app_active=%d responder=%d editable=%d marked=%d selection=%lu:%lu active=%llu:%lu:%lld:%u:%llu overlay=%p overlay_id=%llu:%lu:%lld:%u:%llu overlay_interactive=%u overlay_readonly=%u overlay_rect=%.6f,%.6f,%.6f,%.6f overlay_hidden=%d overlay_declared=%d overlay_matches=%d view=%p view_id=%llu:%lu:%lld:%u:%llu view_rect=%.6f,%.6f,%.6f,%.6f view_hidden=%d view_matches=%d target=%p target_is_overlay=%d scene=%llu frame=%llu",
          tag, focusResult, self.window.isKeyWindow, self.window.isVisible, self.window.isMiniaturized,
          NSApp.isActive, CjguiInputProxyIsFirstResponder(self), self.inputProxy.editable,
          self.inputProxy.hasMarkedText, (unsigned long)selected.location, (unsigned long)selected.length,
          (unsigned long long)self.activeNodeId, (unsigned long)self.activeNodeIndex,
          (long long)self.activeNodeResourceId, self.activeNodeKind,
          (unsigned long long)self.activeProjectionVersion, overlayNode,
          (unsigned long long)(overlayNode ? overlayNode.node.nodeId : 0),
          (unsigned long)(overlayNode ? overlayNode.index : NSNotFound),
          (long long)(overlayNode ? overlayNode.node.resourceId : -1),
          overlayNode ? overlayNode.node.nodeKind : 0,
          (unsigned long long)(overlayNode ? overlayNode.node.projectionVersion : 0),
          overlayNode ? overlayNode.node.isInteractive : 0, overlayNode ? overlayNode.node.isReadOnly : 0,
          overlayNode ? overlayNode.textCaretRect.origin.x : 0.0,
          overlayNode ? overlayNode.textCaretRect.origin.y : 0.0,
          overlayNode ? overlayNode.textCaretRect.size.width : 0.0,
          overlayNode ? overlayNode.textCaretRect.size.height : 0.0,
          overlayNode ? overlayNode.textCaretHidden : 0, overlayNode ? overlayNode.textCaretIsDeclared : 0,
          overlayMatches, viewNode,
          (unsigned long long)(viewNode ? viewNode.node.nodeId : 0),
          (unsigned long)(viewNode ? viewNode.index : NSNotFound),
          (long long)(viewNode ? viewNode.node.resourceId : -1),
          viewNode ? viewNode.node.nodeKind : 0,
          (unsigned long long)(viewNode ? viewNode.node.projectionVersion : 0),
          viewNode ? viewNode.textCaretRect.origin.x : 0.0,
          viewNode ? viewNode.textCaretRect.origin.y : 0.0,
          viewNode ? viewNode.textCaretRect.size.width : 0.0,
          viewNode ? viewNode.textCaretRect.size.height : 0.0,
          viewNode ? viewNode.textCaretHidden : 0, viewMatches, target, target == overlayNode,
          (unsigned long long)session.composableSceneVersion,
          (unsigned long long)(view ? view.frameIndex : 0));
}
#endif

// AppKit uses the global insertion-point period when one is configured. Zero
// explicitly requests a steady caret; an absent or malformed value uses a
// bounded default. The injected period is only available in native test builds.
static uint64_t CjguiCaretBlinkHalfPeriodMicros(void) {
#ifdef CJGUI_INTERNAL_TESTING
    const char *injected = getenv("CJGUI_TEST_CARET_BLINK_HALF_PERIOD_MS");
    if (injected && *injected) {
        char *end = NULL;
        double milliseconds = strtod(injected, &end);
        if (end != injected && *end == '\0' && milliseconds >= 0.0 && milliseconds <= 10000.0)
            return milliseconds == 0.0 ? 0 : (uint64_t)(milliseconds * 1000.0);
    }
#endif
    id preference = [[NSUserDefaults standardUserDefaults] objectForKey:@"NSTextInsertionPointBlinkPeriod"];
    if ([preference respondsToSelector:@selector(doubleValue)]) {
        double milliseconds = [preference doubleValue];
        if (milliseconds == 0.0) return 0;
        if (milliseconds >= 200.0 && milliseconds <= 2000.0)
            return (uint64_t)(milliseconds * 1000.0);
    }
    return 530000;
}

- (CJGuiInternalComposableSceneNode *)caretBlinkTarget {
    CJGuiInternalSession *session = self.session;
    if (!session || session.destroyed || session.closeRequested || !self.window ||
        !self.window.isKeyWindow || !self.window.isVisible || self.window.isMiniaturized ||
        !NSApp.isActive || !CjguiInputProxyIsFirstResponder(self) ||
        !self.inputProxy.editable || self.activeNodeId == 0 ||
        self.activeNodeIndex == NSNotFound || self.inputProxy.selectedRange.length != 0) return nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion &&
            node.node.isInteractive != 0 && node.node.isReadOnly == 0 &&
            CjguiComposableNodeHasGpuText(node.node.nodeKind) &&
            !NSIsEmptyRect(CjguiEffectiveTransferTextCaretRect(session, node))) return node;
    }
    return nil;
}

- (void)applyCaretBlinkPaintState {
    CJGuiInternalComposableSceneNode *target = [self caretBlinkTarget];
    BOOL changed = NO;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (NSIsEmptyRect(node.textCaretRect)) continue;
        BOOL hidden = node != target || !self.caretBlinkVisible;
        if (node.textCaretHidden == hidden) continue;
        node.textCaretHidden = hidden;
        changed = YES;
    }
    if (changed) {
        [self setNeedsDisplay:YES];
        [self scheduleAcceptedScenePresent];
    }
}

- (void)stopCaretBlink {
    self.caretBlinkGeneration += 1;
    self.caretBlinkScheduled = NO;
    self.caretBlinkDeadlineMicros = 0;
    self.caretBlinkVisible = NO;
    [self applyCaretBlinkPaintState];
}

- (void)resetCaretBlink {
    self.caretBlinkGeneration += 1;
    self.caretBlinkScheduled = NO;
    self.caretBlinkVisible = YES;
    self.caretBlinkSelection = self.inputProxy.selectedRange;
    self.caretBlinkBindingEpoch = self.session.ownedTextSessionBindingEpoch;
    uint64_t period = CjguiCaretBlinkHalfPeriodMicros();
    self.caretBlinkDeadlineMicros = period == 0 ? 0 : [self caretBlinkNowMicros] + period;
    [self applyCaretBlinkPaintState];
    [self scheduleCaretBlink];
}

- (void)scheduleCaretBlink {
    if (self.detachedSourcePreparation || self.sourceInputParked) return;
    if (![self caretBlinkTarget]) return;
    if (self.caretBlinkBindingEpoch != self.session.ownedTextSessionBindingEpoch ||
        !NSEqualRanges(self.caretBlinkSelection, self.inputProxy.selectedRange)) {
        [self resetCaretBlink];
        return;
    }
    if (self.caretBlinkScheduled) return;
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testCaretBlinkClockActive) return;
#endif
    if (self.caretBlinkDeadlineMicros == 0) return;
    uint64_t now = [self caretBlinkNowMicros];
    uint64_t remaining = self.caretBlinkDeadlineMicros > now ? self.caretBlinkDeadlineMicros - now : 0;
    self.caretBlinkScheduled = YES;
    uint64_t blinkGeneration = self.caretBlinkGeneration;
    uint64_t token = self.session.rendererSessionToken;
    uint64_t sessionGeneration = self.session.sessionGeneration;
    uint64_t nodeId = self.activeNodeId;
    int64_t resourceId = self.activeNodeResourceId;
    uint32_t kind = self.activeNodeKind;
    uint64_t bindingEpoch = self.caretBlinkBindingEpoch;
    __weak CJGuiInternalComposableSceneOverlay *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remaining * 1000)), dispatch_get_main_queue(), ^{
        CJGuiInternalComposableSceneOverlay *overlay = weakSelf;
        CJGuiInternalSession *live = CjguiLookupSession(token);
        if (!overlay || !live || live.destroyed || live.sessionGeneration != sessionGeneration ||
            live.composableSceneOverlay != overlay || overlay.caretBlinkGeneration != blinkGeneration ||
            overlay.activeNodeId != nodeId || overlay.activeNodeResourceId != resourceId ||
            overlay.activeNodeKind != kind || live.ownedTextSessionBindingEpoch != bindingEpoch) return;
        overlay.caretBlinkScheduled = NO;
        [overlay advanceCaretBlinkAtMicros:[overlay caretBlinkNowMicros]];
    });
}

- (void)advanceCaretBlinkAtMicros:(uint64_t)now {
    if (![self caretBlinkTarget]) { [self stopCaretBlink]; return; }
    if (self.caretBlinkDeadlineMicros == 0 || now < self.caretBlinkDeadlineMicros) {
        [self scheduleCaretBlink];
        return;
    }
    uint64_t period = CjguiCaretBlinkHalfPeriodMicros();
    self.caretBlinkVisible = period == 0 ? YES : !self.caretBlinkVisible;
    self.caretBlinkDeadlineMicros = period == 0 ? 0 : now + period;
    [self applyCaretBlinkPaintState];
    [self scheduleCaretBlink];
}
