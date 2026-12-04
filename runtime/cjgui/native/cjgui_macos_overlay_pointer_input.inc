// AppKit pointer delivery, selection gestures and edge scrolling.

// 双击=选词/簇、三击及以上=选段落。命中展开为字符范围，再取范围两端的
// 布局位置，合成 begin→update→end 指针序列交给产品既有选区流。
- (void)handleMultiClickSelectionForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    NSString *text = CjguiComposableGpuTextValue(node);
    if (text.length == 0) {
        (void)[self beginPointerCaptureForNode:node atPoint:point];
        return;
    }
    CjguiPreparedTextNodeLayout *prepared = node.preparedTextLayout;
    if (!prepared || !prepared.layoutManager || !prepared.container ||
        ![prepared.storage.string isEqualToString:text]) {
        NSData *decoded = CjguiComposableDecodeStyleRuns(
            node.styleRunsSignature ?: self.session.composableTextStyleRunsRaw[@(node.node.nodeId)]);
        prepared = CjguiPrepareTextNodeLayout(node, text, 1.0, decoded, self.session);
        if (!prepared) { return; }
        node.preparedTextLayout = prepared;
    }
    NSLayoutManager *lm = prepared.layoutManager;
    NSPoint local = NSMakePoint(point.x - node.node.x - node.geometry.translateX - prepared.textRect.origin.x,
                                point.y - node.node.y - node.geometry.translateY - prepared.textRect.origin.y);
    NSUInteger charIndex = [lm characterIndexForPoint:local inTextContainer:prepared.container
                        fractionOfDistanceBetweenInsertionPoints:NULL];
    if (charIndex > text.length) charIndex = text.length;
    NSRange range;
    if (self.lastMouseDownClickCount >= 3) {
        // 三击：选段落（换行到换行，无换行则全文）。
        NSUInteger start = charIndex;
        while (start > 0 && [text characterAtIndex:start - 1] != '\n') start--;
        NSUInteger end = charIndex;
        while (end < text.length && [text characterAtIndex:end] != '\n') end++;
        if (end < text.length) end++; // 含换行
        range = NSMakeRange(start, end - start);
    } else {
        // 双击：**CJK 选两个字**（苹果/华为惯例），拉丁/数字选词——先取组合簇，
        // 判断簇内字符类型再扩展。
        CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex((CFStringRef)text,
            MIN(charIndex, text.length - 1));
        NSUInteger start = cluster.location;
        NSUInteger end = cluster.location + cluster.length;
        unichar firstChar = [text characterAtIndex:MIN(cluster.location, text.length - 1)];
        BOOL isCJK = (firstChar >= 0x4E00 && firstChar <= 0x9FFF) ||
                     (firstChar >= 0x3400 && firstChar <= 0x4DBF) ||
                     (firstChar >= 0xF900 && firstChar <= 0xFAFF);
        if (isCJK) {
            // CJK：恰好**两个**汉字（含此簇）；若不在文首且前一字也是 CJK，
            // 取前一字+本字；否则取本字+后一字。不再扫到词/标点边界（曾选
            // 到整句——用户反例：双击一下选的比较长）。
            NSUInteger chars = 0;
            NSUInteger scanStart = cluster.location;
            // 向前找前一个 CJK 簇
            if (scanStart > 0) {
                CFRange prev = CFStringGetRangeOfComposedCharactersAtIndex(
                    (CFStringRef)text, scanStart - 1);
                unichar prevChar = [text characterAtIndex:prev.location];
                BOOL prevCJK = (prevChar >= 0x4E00 && prevChar <= 0x9FFF);
                if (prevCJK && prev.location + prev.length == scanStart) {
                    start = prev.location;
                    chars = 1;
                }
            }
            chars += cluster.length;
            // 向后取下一簇凑满 2 字
            while (chars < 2 && end < text.length) {
                CFRange next = CFStringGetRangeOfComposedCharactersAtIndex(
                    (CFStringRef)text, end);
                unichar nextChar = [text characterAtIndex:next.location];
                BOOL nextCJK = (nextChar >= 0x4E00 && nextChar <= 0x9FFF);
                if (!nextCJK || next.location != end) break;
                end += next.length;
                chars++;
            }
        } else {
            // 拉丁/数字：向两侧扩展到词边界（空格/标点/换行）。
            static NSCharacterSet *breakSet = nil;
            if (!breakSet) {
                breakSet = [NSCharacterSet characterSetWithCharactersInString:
                    @" \t\n\r,.!?;:()[]{}\"'<>|/\\@#$%^&*_-+=~`"];
            }
            while (start > 0 && ![breakSet characterIsMember:[text characterAtIndex:start - 1]]) start--;
            while (end < text.length && ![breakSet characterIsMember:[text characterAtIndex:end]]) end++;
        }
        range = NSMakeRange(start, end - start);
    }
    // 取范围两端的布局位置（局部坐标 → 场景坐标）。
    NSUInteger startGlyph = [lm glyphIndexForCharacterAtIndex:range.location];
    NSUInteger endGlyph = [lm glyphIndexForCharacterAtIndex:
        MIN(NSMaxRange(range) - 1, text.length - 1)];
    NSRect startLine, endLine;
    startLine = [lm lineFragmentRectForGlyphAtIndex:startGlyph effectiveRange:NULL];
    endLine = [lm lineFragmentRectForGlyphAtIndex:endGlyph effectiveRange:NULL];
    CGFloat endX;
    NSUInteger endCharBoundary = NSMaxRange(range);
    if (endCharBoundary < text.length) {
        // 范围末尾的边界=下一字符的左缘（曾取末字左缘——产品命中解析到该
        // 字前边界，选区因此只含一个字——用户反例：双击只选一个字）。
        NSUInteger nextGlyph = [lm glyphIndexForCharacterAtIndex:endCharBoundary];
        endX = [lm locationForGlyphAtIndex:nextGlyph].x;
    } else {
        NSRect usedRect = [lm lineFragmentUsedRectForGlyphAtIndex:endGlyph effectiveRange:NULL];
        endX = NSMaxX(usedRect);
    }
    NSPoint startPos = NSMakePoint(
        [lm locationForGlyphAtIndex:startGlyph].x + node.node.x + node.geometry.translateX + prepared.textRect.origin.x,
        NSMidY(startLine) + node.node.y + node.geometry.translateY + prepared.textRect.origin.y);
    NSPoint endPos = NSMakePoint(
        endX + node.node.x + node.geometry.translateX + prepared.textRect.origin.x,
        NSMidY(endLine) + node.node.y + node.geometry.translateY + prepared.textRect.origin.y);
    // 展开 begin→update→end：产品既有拖选流按 anchor=start、caret=end 建选区。
    if (![self beginPointerCaptureForNode:node atPoint:startPos]) return;
    (void)[self updatePointerCaptureAtPoint:endPos];
    [self endPointerCaptureAtPoint:endPos cancelled:NO];
}

- (BOOL)beginPointerCaptureForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    if (!CjguiComposableNodeCanCapturePointer(node)) return NO;
    [self cancelPointerCapture];
    // A pointer control is also a keyboard control.  Keep native focus on
    // the exact captured node so the following Arrow key follows the same
    // Cangjie-owned control route as a physical drag.
    // An interactive image is a pointer surface. It does not take over the
    // text receiver while its owner previews or cancels a drag.
    BOOL preservesFocus = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
        (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && self.session.ownedTextSessionEnabled) ||
        (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER &&
         (node.node.semanticState & CJGUI_INTERNAL_COMPOSABLE_PRESERVE_POINTER_FOCUS) != 0);
    if (!preservesFocus)
        [self focusNode:node enqueue:YES];
    if (self.session.nextPointerGestureEpoch == UINT64_MAX) return NO;
    self.pointerCaptureActive = YES;
    self.pointerCaptureGestureEpoch = ++self.session.nextPointerGestureEpoch;
    self.pointerCaptureOriginMouseButtons = NSEvent.pressedMouseButtons;
    self.pointerCaptureNodeId = node.node.nodeId;
    self.pointerCaptureResourceId = node.node.resourceId;
    self.pointerCaptureNodeKind = node.node.nodeKind;
    self.pointerCaptureOriginNodeId = node.node.nodeId;
    self.pointerCaptureOriginResourceId = node.node.resourceId;
    self.pointerCaptureOriginNodeKind = node.node.nodeKind;
    self.pointerCaptureOriginProjectionVersion = node.node.projectionVersion;
    self.pointerCaptureHasContinued = NO;
    self.pointerCaptureBoundaryStopped = NO;
    self.pointerCaptureBoundaryGestureEpoch = 0;
    self.pointerCaptureBoundaryResidenceDeadlineMicros = 0;
    self.pointerCaptureX = point.x;
    self.pointerCaptureY = point.y;
    if (!CjguiEnqueueComposableCapturedPointerInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN,
            node, point, self.pointerCaptureGestureEpoch)) {
        [self cancelPointerCapture];
        return NO;
    }
    return YES;
}
// A product-owned pointer drag on a TEXT node (Pharos source mode draws the body
// as COMPOSABLE_TEXT, which mouseDownForNode: hands to pointer capture) must get
// the same edge behaviour as the framework's own text-selection drag. Sliders,
// dividers and other captured controls are deliberately excluded: scrolling the
// view while dragging a slider would be wrong.
- (BOOL)pointerCaptureEdgeScrollTargetForNode:(CJGuiInternalComposableSceneNode *)node
                                      atPoint:(NSPoint)point
                               outScrollIndex:(NSUInteger *)outScrollIndex
                                     outDelta:(CGFloat *)outDelta {
    if (outScrollIndex) *outScrollIndex = NSNotFound;
    if (outDelta) *outDelta = 0.0;
    if (!node || !CjguiComposableNodeHasGpuText(node.node.nodeKind)) return NO;
    // The pointer is OUTSIDE the container by construction when the edge band
    // fires, so the scroll owner cannot be found from the point. Resolve it from
    // the dragged node's own geometry instead: the scroll region that encloses
    // the node is the one whose viewport the drag is moving.
    NSRect nodeVisible = NSIntersectionRect(CjguiComposableRect(node, self),
                                            CjguiComposableVisualClipBounds(node));
    NSPoint nodeCentre = NSMakePoint(NSMidX(nodeVisible), NSMidY(nodeVisible));
    CJGuiInternalComposableSceneNode *scrollNode = nil;
    if (self.dragEdgeViewportIdentity && self.pointerCaptureActive) {
        for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
            if (candidate.node.nodeId == self.dragEdgeScrollOwnerNode &&
                candidate.node.resourceId == self.dragEdgeScrollOwnerResource &&
                candidate.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA) {
                scrollNode = candidate; break;
            }
        }
        if (!scrollNode) return NO;
    } else if (NSIsEmptyRect(nodeVisible)) return NO;
    for (CJGuiInternalComposableSceneNode *candidate in [self.nodes reverseObjectEnumerator]) {
        if (scrollNode) break;
        if (candidate.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
            candidate.node.wheelScrollable == 0) continue;
        NSRect candidateRect = CjguiComposableRect(candidate, self);
        if (NSPointInRect(nodeCentre, candidateRect) &&
            CjguiPointInComposableNodeClip(nodeCentre, candidate, self)) {
            scrollNode = candidate; break;
        }
    }
    if (!scrollNode) return NO;
    NSRect visible = NSIntersectionRect(CjguiComposableRect(scrollNode, self),
                                        CjguiComposableVisualClipBounds(scrollNode));
    if (NSIsEmptyRect(visible)) return NO;
    CGFloat lineHeight = CjguiComposableLineHeight(node.node.lineHeightPoints) > 0.0
        ? node.node.lineHeightPoints : MAX(1.0,
            [self.inputProxy.layoutManager defaultLineHeightForFont:self.inputProxy.font]);
    CGFloat margin = MIN(lineHeight, NSHeight(visible) / 3.0);
    CGFloat top = NSMinY(visible) + margin;
    CGFloat bottom = NSMaxY(visible) - margin;
    CGFloat magnitude = 0.0;
    if (point.y < top) magnitude = CjguiDragEdgeScrollRows(top - point.y) * lineHeight;
    else if (point.y > bottom) magnitude = CjguiDragEdgeScrollRows(point.y - bottom) * lineHeight;
    if (magnitude == 0.0) return NO;
    // Same channel the wheel uses, so the product's viewport stays authoritative.
    // A negative deltaY moves the content forward (the product computes
    // `-wheel.deltaY` slots), so dragging past the BOTTOM edge sends -magnitude.
    double deltaY = (point.y > bottom) ? -(double)magnitude : (double)magnitude;
    if (outScrollIndex) *outScrollIndex = scrollNode.index;
    if (outDelta) *outDelta = (CGFloat)deltaY;
    if (getenv("CJGUI_DRAG_EDGE_TRACE"))
        fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_RESOLVE point_y=%.2f top=%.2f bottom=%.2f delta=%.2f node=%llu scroll=%llu\n",
            point.y, top, bottom, deltaY, (unsigned long long)node.node.nodeId,
            (unsigned long long)scrollNode.node.nodeId);
    return YES;
}

- (void)applyPointerCaptureEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node
                                     atPoint:(NSPoint)point {
    uint64_t now=CjguiCaretBlinkClockMicros();
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testDragEdgeScrollClockActive) now=self.testDragEdgeScrollNowMicros;
#endif
    [self applyPointerCaptureEdgeScrollForNode:node atPoint:point atMicros:now];
}
- (void)applyPointerCaptureEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node
                                     atPoint:(NSPoint)point atMicros:(uint64_t)now {
    NSUInteger scrollIndex = NSNotFound;
    CGFloat deltaY = 0.0;
    if (![self pointerCaptureEdgeScrollTargetForNode:node atPoint:point outScrollIndex:&scrollIndex
        outDelta:&deltaY]) {
        // Back inside the band: the gesture stops driving scroll, and nothing queued is replayed.
        [self stopDragEdgeScroll];
        return;
    }
    // Distance-based auto-scroll is measured in logical points, just like a
    // precise AppKit wheel. Coarse encoding would discard the magnitude and
    // turn even a subpixel residence tick into a half-viewport step.
    CjguiDragEdgeDemand demand=self.dragEdgeDemand;
    CjguiAdvanceDragEdgeDemand(&demand,now,(double)deltaY,-(double)self.dragEdgeLastAcceptedOffset);
    self.dragEdgeDemand=demand;
    double requestedDelta=demand.desired-demand.sent;
    NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|0|%.17f|1|0|0", requestedDelta];
    if (self.dragEdgeScrollPhase == 0 && fabs(requestedDelta)>1e-12) {
        if (CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL,
            scrollIndex, payload, NSMakeRange(0, 0))) {
            // Same private field already carried through the actual async pump.
            self.session.pendingInteractions.lastObject.bindingEpoch = self.pointerCaptureGestureEpoch;
            self.dragEdgeScrollPhase = 1;
            demand.sent=demand.desired;self.dragEdgeDemand=demand;
            CjguiFrameCadenceEvent(self.session,"wheel",self.session.view.frameIndex,0);
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_ENQUEUE gesture=%llu node=%llu owner_index=%lu delta=%.17f point=%.2f:%.2f\n",
                    (unsigned long long)self.pointerCaptureGestureEpoch,
                    (unsigned long long)node.node.nodeId, (unsigned long)scrollIndex,
                    requestedDelta, point.x, point.y);
        }
    }
    // The pointer is out of band. Hold the gesture so a STATIONARY pointer keeps scrolling; the
    // event-driven call above only covers the moments a drag event actually arrives.
    [self armDragEdgeScrollForNode:node atPoint:point source:CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE];
}

// MARK: - Edge auto-scroll residence

- (void)scheduleDragEdgeScroll {
    if (!self.dragEdgeScrollActive || self.dragEdgeScrollScheduled) return;
    // A held pointer owns at most one request. Its completion will schedule
    // the remaining original deadline; polling while busy spends no opportunity.
    if (self.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
        (self.dragEdgeScrollPhase != 0 || self.pointerCaptureContinuation.paused)) return;
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testDragEdgeScrollClockActive) return;
#endif
    uint64_t now = CjguiCaretBlinkClockMicros();
    uint64_t remaining = self.dragEdgeScrollDeadlineMicros > now ? self.dragEdgeScrollDeadlineMicros - now : 0;
    self.dragEdgeScrollScheduled = YES;
    uint64_t generation = self.dragEdgeScrollGeneration;
    uint64_t token = self.session.rendererSessionToken;
    uint64_t sessionGeneration = self.session.sessionGeneration;
    __weak CJGuiInternalComposableSceneOverlay *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remaining * 1000)), dispatch_get_main_queue(), ^{
        CJGuiInternalComposableSceneOverlay *overlay = weakSelf;
        CJGuiInternalSession *live = CjguiLookupSession(token);
        if (!overlay || !live || live.destroyed || live.sessionGeneration != sessionGeneration ||
            live.composableSceneOverlay != overlay || overlay.dragEdgeScrollGeneration != generation) return;
        overlay.dragEdgeScrollScheduled = NO;
        [overlay advanceDragEdgeScrollAtMicros:CjguiCaretBlinkClockMicros()];
    });
}

- (void)armDragEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point
                          source:(uint32_t)source {
    [self armDragEdgeScrollForNode:node atPoint:point source:source residenceDeadline:0];
}
- (void)armDragEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point
                          source:(uint32_t)source residenceDeadline:(uint64_t)deadline {
    if (!node) { [self stopDragEdgeScroll]; return; }
    // Rebinding the same held gesture to its next accepted node must not move
    // an already promised residence tick into the future. stop/cancel owns a
    // new residence; changing the input source also starts a new cadence.
    BOOL continuingResidence = self.dragEdgeScrollActive && self.dragEdgeScrollSource == source &&
        self.dragEdgeScrollDeadlineMicros != 0;
    // Only an existing proven B continuation supplies this promise. Retire
    // its old wake; one asynchronous timer resolves the current point on B.
    // Do not carry A's demand, offsets or missed ticks through this handoff.
    uint64_t resumedDeadline=source==CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE && self.pointerCaptureActive
        ? deadline : 0;
    if(resumedDeadline) {
        self.dragEdgeScrollGeneration += 1;
        self.dragEdgeScrollScheduled = NO;
    }
    self.pointerCaptureBoundaryStopped = NO;
    self.pointerCaptureBoundaryGestureEpoch = 0;
    self.dragEdgeScrollActive = YES;
    self.dragEdgeScrollSource = source;
    self.dragEdgeScrollNodeId = node.node.nodeId;
    self.dragEdgeScrollResourceId = node.node.resourceId;
    self.dragEdgeScrollNodeKind = node.node.nodeKind;
    self.dragEdgeScrollPointX = point.x;
    self.dragEdgeScrollPointY = point.y;
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testDragEdgeScrollClockActive) {
        // The test owns the cadence: fire on the next explicit advance instead of a real deadline.
        self.dragEdgeScrollDeadlineMicros = 0;
    } else
#endif
    {
        if(resumedDeadline)
            self.dragEdgeScrollDeadlineMicros=resumedDeadline;
        else if (!continuingResidence)
            self.dragEdgeScrollDeadlineMicros = CjguiCaretBlinkClockMicros() + CjguiDragEdgeScrollPeriodMicros();
    }
    [self scheduleDragEdgeScroll];
}

- (void)stopDragEdgeScroll {
    if (self.dragEdgeScrollActive && getenv("CJGUI_DRAG_EDGE_TRACE"))
        fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_STOP gesture=%llu phase=%u node=%llu generation=%llu\n",
            (unsigned long long)self.pointerCaptureGestureEpoch, self.dragEdgeScrollPhase,
            (unsigned long long)self.dragEdgeScrollNodeId,
            (unsigned long long)self.dragEdgeScrollGeneration);
    self.dragEdgeScrollGeneration += 1;
    self.dragEdgeScrollActive = NO;
    self.dragEdgeScrollScheduled = NO;
    self.dragEdgeScrollDeadlineMicros = 0;
    self.pointerCaptureBoundaryResidenceDeadlineMicros = 0;
    self.dragEdgeScrollPhase = 0;
    self.dragEdgeDemand=(CjguiDragEdgeDemand){0};
    self.dragEdgeScrollRequestGeneration = 0;
    self.dragEdgeScrollExpectedOffset = 0;
    self.dragEdgeScrollRequestAcceptedOffset = 0;
    self.dragEdgeScrollRequestSceneVersion = 0;
    self.dragEdgeViewportIdentity = 0;
    self.dragEdgeViewportBinding = 0;
    self.dragEdgeScrollOwnerNode = 0;
    self.dragEdgeSelectionTransfer = 0;
    self.pointerCaptureBoundaryStopped = NO;
    self.pointerCaptureBoundaryGestureEpoch = 0;
    self.pointerCaptureBoundaryViewportIdentity = 0;
    self.pointerCaptureBoundaryViewportBinding = 0;
    self.pointerCaptureBoundaryViewportNode = 0;
    self.pointerCaptureBoundaryViewportResource = 0;
    self.pointerCaptureBoundaryRequestGeneration = 0;
    self.pointerCaptureBoundaryAcceptedOffset = 0;
}

/// One bounded residence tick. The stored point is re-evaluated against the CURRENT accepted
/// geometry, so a scene advance (new viewport, new node rect) moves the gesture端 forward instead
/// of freezing the old one. No backlog: nothing is queued for time that was not ticked.
- (void)advanceDragEdgeScrollAtMicros:(uint64_t)now {
    CjguiFrameCadenceEvent(self.session,"residence",self.session.view.frameIndex,now);
#ifdef CJGUI_INTERNAL_TESTING
    if (self.testDragEdgeScrollClockActive) self.testDragEdgeScrollNowMicros=now;
#endif
    if (!self.dragEdgeScrollActive) { [self stopDragEdgeScroll]; return; }
    if (self.pointerCaptureContinuation && self.pointerCaptureContinuation.paused) return;
    if (self.dragEdgeScrollDeadlineMicros != 0 && now < self.dragEdgeScrollDeadlineMicros) {
        [self scheduleDragEdgeScroll]; return;
    }
    CJGuiInternalComposableSceneNode *node = nil;
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.dragEdgeScrollNodeId &&
            candidate.node.resourceId == self.dragEdgeScrollResourceId &&
            candidate.node.nodeKind == self.dragEdgeScrollNodeKind) {
            node = candidate; break;
        }
    }
    if (!node) { [self stopDragEdgeScroll]; return; }
    NSPoint point = NSMakePoint(self.dragEdgeScrollPointX, self.dragEdgeScrollPointY);
    if (self.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
        self.dragEdgeScrollPhase != 0) {
        // Keep the existing bounded real-time target integration. It neither
        // enqueues while busy nor spends the residence opportunity; completion
        // owns the next wake, with this exact deadline still outstanding.
        uint64_t deadline=self.dragEdgeScrollDeadlineMicros;
        [self applyPointerCaptureEdgeScrollForNode:node atPoint:point atMicros:now];
        if(self.dragEdgeScrollActive) self.dragEdgeScrollDeadlineMicros=deadline;
        return;
    }
    // Only an executable opportunity starts the next period. Set it before
    // the existing arm path can schedule, avoiding an expired zero-delay wake.
    self.dragEdgeScrollDeadlineMicros = now + CjguiDragEdgeScrollPeriodMicros();
    if (self.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_TEXT_DRAG) {
        if (![self continueActiveTextDragForNode:node atPoint:point]) {
            [self clearDraggingSelection];
            [self stopDragEdgeScroll];
            return;
        }
    } else {
        [self applyPointerCaptureEdgeScrollForNode:node atPoint:point atMicros:now];
    }
    if (!self.dragEdgeScrollActive) return;
    // The executing opportunity owns the next period across a node re-arm.
    self.dragEdgeScrollDeadlineMicros = now + CjguiDragEdgeScrollPeriodMicros();
    [self scheduleDragEdgeScroll];
}

- (BOOL)updatePointerCaptureAtPoint:(NSPoint)point {
    CjguiFrameCadenceEvent(self.session,"pointer",self.session.view.frameIndex,0);
    CJGuiInternalComposableSceneNode *node = [self capturedPointerNode];
    if (!node) {
        [self cancelPointerCapture];
        return NO;
    }
    self.pointerCaptureX = point.x;
    self.pointerCaptureY = point.y;
    [self applyPointerCaptureEdgeScrollForNode:node atPoint:point];
    return CjguiEnqueueComposableCapturedPointerInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE,
            node, point, self.pointerCaptureGestureEpoch);
}
- (void)endPointerCaptureAtPoint:(NSPoint)point cancelled:(BOOL)cancelled {
    CjguiFrameCadenceEvent(self.session,"pointer_end",self.session.view.frameIndex,cancelled);
    if (getenv("CJGUI_DRAG_EDGE_TRACE"))
        fprintf(stderr, "CJGUI_POINTER_CAPTURE_END gesture=%llu cancelled=%d point=%.2f:%.2f\n",
            (unsigned long long)self.pointerCaptureGestureEpoch, (int)cancelled, point.x, point.y);
    // Release ends the residence: nothing queued for time that was never ticked is replayed.
    [self stopDragEdgeScroll];
    CJGuiInternalComposableSceneNode *node = [self capturedPointerNode];
    if (!node) {
        [self cancelPointerCapture];
        return;
    }
    self.pointerCaptureX = point.x;
    self.pointerCaptureY = point.y;
    (void)CjguiEnqueueComposableCapturedPointerInteraction(
        self.session,
        cancelled ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL :
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END,
        node,
        point,
        self.pointerCaptureGestureEpoch
    );
    [self cancelPointerCapture];
}
- (void)beginTextSelectionForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    [self focusNode:node enqueue:YES];
    NSUInteger character = [self characterIndexAtPoint:point forNode:node];
    self.draggingNodeId = node.node.nodeId;
    self.draggingNodeResourceId = node.node.resourceId;
    self.draggingProjectionVersion = node.node.projectionVersion;
    self.draggingNodeKind = node.node.nodeKind;
    self.draggingAnchor = character;
    CJGuiInternalSession *ctx = self.session;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    const NSEventModifierFlags selectionModifiers = NSEventModifierFlagShift | NSEventModifierFlagOption |
        NSEventModifierFlagCommand | NSEventModifierFlagControl;
    self.installedSourcePointerDown = nil;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        !node.node.isReadOnly && self.lastMouseDownClickCount <= 1 &&
        !(ctx.pointerModifierFlags & selectionModifiers) && !self.sourceInputParked &&
        basis.selectionTransferId && basis.selectionTransferId == ctx.selectionReceiptTransferId &&
        ctx.selectionReceiptNativeRevision == self.installedRangeSelectionRevision &&
        ctx.installedRangeLocalTailSequence == ctx.installedRangeObservedAckSequence &&
        !ctx.selectionTransferId && !ctx.activeCaretNavigation && !ctx.installedRangeReservation &&
        !ctx.claimedInstalledRangeIntent && CjguiInstalledRangeBasisMatchesActual(ctx, self)) {
        self.installedSourcePointerDown = CjguiCaptureCaretInputSnapshot(ctx);
        // Keep the certified A until the click ends. Mutating the proxy now
        // would let the next key capture a new native revision under A's receipt.
        if (self.installedSourcePointerDown) return;
    }
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, character, character);
    (void)CjguiEnqueueComposableInteraction(self.session,
                                            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
                                            node.index, @"", self.inputProxy.selectedRange);
    CjguiStampPointerPositionOnQueuedInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED, node.index, point);
    CjguiStampPointerModifiersOnQueuedInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED, node.index);
    [self setNeedsDisplay:YES];
}
- (void)finishInstalledSourceClickAtPoint:(NSPoint)point {
    CjguiCaretInputSnapshot *down = self.installedSourcePointerDown;
    if (!down) return;
    self.installedSourcePointerDown = nil;
    CJGuiInternalSession *ctx = self.session;
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    if (!node || node != [self nodeAtPoint:point] || ![ctx.window isKeyWindow] ||
        node.node.nodeId != down.candidate.nodeId || node.node.resourceId != down.candidate.resourceId ||
        node.node.nodeKind != down.nodeKind ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, self) ||
        !CjguiFrozenCaretSourceMatchesActual(ctx, down)) return;
    NSUInteger character = [self characterIndexAtPoint:point forNode:node];
    NSRange caret = CjguiComposedSelection(self.inputProxy.string, character, character);
    if (NSEqualRanges(caret, down.selection)) return;
    uint32_t kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE;
    if (!CjguiEnqueueComposableInteraction(ctx, kind, node.index, @"source_mirror_click", caret)) return;
    CJGuiInternalQueuedInteraction *queued = ctx.pendingInteractions.lastObject;
    queued.installedSourcePointerSelection = YES;
    CjguiStampKeyboardModifiersOnQueuedInteraction(ctx, kind, node.index, 0);
    if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE"))
        fprintf(stderr, "CJGUI_SOURCE_MIRROR_POINTER sequence=%llu binding=%llu origin=%llu utf16=%lu\n",
            (unsigned long long)queued.inputSequence, (unsigned long long)down.candidate.bindingEpoch,
            (unsigned long long)down.selectionRevision, (unsigned long)caret.location);
}

- (void)dismissDetachedSourceReading {
    [self.detachedSourceReading removeFromSuperview];
    self.detachedSourceReading = nil;
}

- (CjguiDetachedSourceReading *)currentDetachedSourceReading {
    CjguiDetachedSourceReading *reading = self.detachedSourceReading;
    if (!reading) return nil;
    CJGuiInternalSession *ctx = self.session;
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    if (reading.binding != ctx.ownedTextSessionBindingEpoch ||
        reading.transfer != ctx.selectionReceiptTransferId ||
        reading.nodeId != node.node.nodeId || reading.resource != node.node.resourceId ||
        node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        !CjguiInputProxyIsFirstResponder(self) ||
        !NSEqualRects(reading.frame, NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0))) {
        [self dismissDetachedSourceReading];
        return nil;
    }
    return reading;
}

- (void)resumeDetachedSourceReadingForKey:(NSEvent *)event {
    CjguiDetachedSourceReading *reading = [self currentDetachedSourceReading];
    if (!reading || reading.clickSequence || self.inputProxy.hasMarkedText ||
        (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))) return;
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    [self dismissDetachedSourceReading];
    [self revealActiveMultilineCaret:node];
    [self refreshGpuTextForActiveInput];
    [self setNeedsDisplay:YES];
    if (!self.activeTextTexturePreparationFailed) [self scheduleAcceptedScenePresent];
}

- (void)finishDetachedReadingClick:(CjguiDetachedSourceReading *)reading atPoint:(NSPoint)point {
    if (!reading.pressed) return;
    reading.pressed = NO;
    if (reading.clickSequence || reading.pressMoved || !NSPointInRect(point, reading.frame) ||
        reading.pressOffset != NSMinY(reading.contentView.bounds) ||
        hypot(point.x - reading.pressPoint.x, point.y - reading.pressPoint.y) > 4.0) return;
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    if (node != [self nodeAtPoint:point] || !CjguiInstalledRangeBasisMatchesActual(self.session, self)) return;
    NSTextView *text = (NSTextView *)reading.documentView;
    NSPoint local = [text convertPoint:point fromView:self];
    NSUInteger position = [text.layoutManager characterIndexForPoint:local inTextContainer:text.textContainer
        fractionOfDistanceBetweenInsertionPoints:NULL];
    if (position == NSNotFound || position > text.string.length) return;
    NSString *intent = [NSString stringWithFormat:@"source_reading_click:%llu:%lu",
        (unsigned long long)reading.lease, (unsigned long)position];
    uint32_t kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE;
    if (!CjguiEnqueueComposableInteraction(self.session, kind, node.index, intent, NSMakeRange(0, 0))) return;
    CjguiStampKeyboardModifiersOnQueuedInteraction(self.session, kind, node.index, 0);
    CJGuiInternalQueuedInteraction *event = self.session.pendingInteractions.lastObject;
    if ([event.formText isEqualToString:intent]) reading.clickSequence = event.inputSequence;
    if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE"))
        fprintf(stderr, "CJGUI_DETACHED_SOURCE_POINTER lease=%llu sequence=%llu local=%lu\n",
            (unsigned long long)reading.lease, (unsigned long long)reading.clickSequence, (unsigned long)position);
}

- (BOOL)routeDetachedSourcePointerEvent:(NSEvent *)event {
    NSEventType type = event.type;
    if (type != NSEventTypeLeftMouseDown && type != NSEventTypeLeftMouseUp &&
        type != NSEventTypeLeftMouseDragged) return NO;
    CjguiDetachedSourceReading *reading = [self currentDetachedSourceReading];
    if (!reading) return NO;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (type == NSEventTypeLeftMouseDown) {
        if (!NSPointInRect(point, reading.frame) || [self nodeAtPoint:point] != [self activeFocusableNode]) {
            [self dismissDetachedSourceReading];
            return NO;
        }
        self.session.pointerModifierFlags = (int64_t)event.modifierFlags;
        reading.pressed = !reading.clickSequence;
        reading.pressMoved = NO;
        reading.pressPoint = point;
        reading.pressOffset = NSMinY(reading.contentView.bounds);
        return YES;
    }
    if (!reading.pressed) return NO;
    if (type == NSEventTypeLeftMouseDragged) {
        if (hypot(point.x - reading.pressPoint.x, point.y - reading.pressPoint.y) > 4.0) reading.pressMoved = YES;
        return YES;
    }
    [self finishDetachedReadingClick:reading atPoint:point];
    return YES;
}

- (void)mouseDownForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    uint32_t kind = node.node.nodeKind;
    // A TEXT-content node the product did NOT make pointer-interactive has no
    // owner for its drag. The framework only delivers pointer phases to a node
    // that opted in (isPointerCapturable requires style.pointerInteractive), so
    // capturing it natively by KIND left the gesture owned by nobody: the
    // product never saw POINTER_BEGIN and the framework never took the text
    // drag. GPUI dispatches mouse events along the hit path and the editor
    // element owns its own drag, so a single owner is the reference model: when
    // the node did not opt into pointer delivery, the framework takes the text
    // drag exactly as it does for a text input. Measured on the product: a
    // non-interactive body node produced a caret but no selection.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && node.node.isInteractive == 0) {
        if (getenv("CJGUI_DRAG_ROUTE_TRACE"))
            fprintf(stderr, "CJGUI_DOWN_ROUTE branch=text_selection_unopted_text\n");
        [self beginTextSelectionForNode:node atPoint:point];
        return;
    }
    if (node.node.isInteractive == 0) return;
    // Discriminating record for "the caret appears but a drag selects nothing":
    // which node kind was hit, and which routing branch therefore owns the drag.
    if (getenv("CJGUI_DRAG_ROUTE_TRACE"))
        fprintf(stderr, "CJGUI_DOWN_ROUTE node=%llu kind=%u interactive=%u readonly=%u capture=%d textinput=%d pressable=%d clickCount=%lu\n",
            (unsigned long long)node.node.nodeId, (unsigned)kind, (unsigned)node.node.isInteractive,
            (unsigned)node.node.isReadOnly, (int)CjguiComposableNodeAcceptsPointerCapture(kind),
            (int)CjguiComposableNodeIsTextInput(kind), (int)CjguiComposableNodeIsPressable(kind),
            (unsigned long)self.lastMouseDownClickCount);
    if (CjguiComposableNodeAcceptsPointerCapture(kind)) {
        // 多击选词/选段（用户报告缺失）：双击选词/簇、三击选段落——展开为
        // begin(起点)→update(终点)→end(终点) 的指针序列，走产品**既有**拖选
        // 流（不改 Node/Event ABI）。
        if (self.lastMouseDownClickCount >= 2 &&
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
            if (getenv("CJGUI_DRAG_ROUTE_TRACE")) fprintf(stderr, "CJGUI_DOWN_ROUTE branch=multi_click_text\n");
            [self handleMultiClickSelectionForNode:node atPoint:point];
            return;
        }
        if (getenv("CJGUI_DRAG_ROUTE_TRACE")) fprintf(stderr, "CJGUI_DOWN_ROUTE branch=pointer_capture\n");
        (void)[self beginPointerCaptureForNode:node atPoint:point];
        return;
    }
    if (CjguiComposableNodeIsTextInput(kind)) {
        if (getenv("CJGUI_DRAG_ROUTE_TRACE")) fprintf(stderr, "CJGUI_DOWN_ROUTE branch=text_selection\n");
        [self beginTextSelectionForNode:node atPoint:point];
        return;
    }
    if (node.node.isReadOnly != 0) return;
    if (CjguiComposableNodeIsPressable(kind)) {
        [self beginPressForNode:node atPoint:point];
        return;
    }
    self.lastPointerDownPoint = point;
    [self mouseDownForNode:node];
}
- (void)mouseDownForNode:(CJGuiInternalComposableSceneNode *)node {
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0) return;
    if (CjguiComposableNodeIsTextInput(kind)) { [self focusNode:node enqueue:YES]; return; }
    if (node.node.isReadOnly != 0) return;
    NSUInteger pairStart = self.session.pendingInteractions.count;
    [self focusNode:node enqueue:YES];
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *next = [node.value isEqualToString:@"true"] ? @"false" : @"true";
        (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, node.index, next, NSMakeRange(0, 0));
        CjguiStampPointerModifiersOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, node.index);
        CjguiStampPointerPositionOnQueuedInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED, node.index, self.lastPointerDownPoint);
        CjguiStampActualActivationPair(self.session, pairStart);
        return;
    }
    (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, node.index, @"", NSMakeRange(0, 0));
    CjguiStampPointerModifiersOnQueuedInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, node.index);
    CjguiStampPointerPositionOnQueuedInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, node.index, self.lastPointerDownPoint);
    CjguiStampActualActivationPair(self.session, pairStart);
}
- (void)setText:(NSString *)text forNode:(CJGuiInternalComposableSceneNode *)node {
    self.activeTextRangeEditPending = NO;
    [self focusNode:node enqueue:NO]; self.applyingProjection = YES; self.inputProxy.string = text ?: @"";
    self.inputProxy.selectedRange = NSMakeRange(self.inputProxy.string.length, 0); self.applyingProjection = NO;
    // Same rule as a human keystroke: the proxy now holds text the committed projection does
    // not, and the value change queued below has not been judged yet.
    [self recordActiveLocalEdit];
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        self.activeTextFallbackHasPendingEdit = NO;
        [self markActiveTextFallbackRunsDirtyForWholeValue];
#ifdef CJGUI_INTERNAL_TESTING
        self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
        [self refreshGpuTextForActiveInput];
    }
    (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED, node.index, self.inputProxy.string, self.inputProxy.selectedRange);
}
- (void)mouseDown:(NSEvent *)event {
    CjguiOwnedPointerTrace(self.session,event,"overlay_entry",NO);
    BOOL deferred=CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0));
    CjguiOwnedPointerTrace(self.session,event,"overlay_defer_result",deferred);
    if (deferred) return;
    CjguiTraceWindowInputGeometry(self.session, "overlay_down", event);
    self.session.pointerModifierFlags = (int64_t)event.modifierFlags;
    self.lastMouseDownClickCount = event.clickCount;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.session.composableContextMenuGuardEnabled &&
        self.session.composableContextMenuGuardSceneVersion == self.session.composableSceneVersion &&
        !NSPointInRect(point, self.session.composableContextMenuGuardBounds)) {
        CJGuiInternalComposableSceneNode *layerNode = nil;
        for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
            if (candidate.node.nodeId == self.session.composableContextMenuGuardLayerNodeId &&
                candidate.node.resourceId == self.session.composableContextMenuGuardResourceId &&
                candidate.node.nodeKind == self.session.composableContextMenuGuardNodeKind &&
                candidate.node.inputScope == self.session.composableContextMenuGuardLayerScope) {
                layerNode = candidate;
                break;
            }
        }
        if (layerNode) {
            NSString *reason = [NSString stringWithFormat:@"outside:%llu",
                (unsigned long long)self.session.composableContextMenuGuardRequestId];
            BOOL queued = CjguiEnqueueComposableInteraction(self.session,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER,
                layerNode.index, reason, NSMakeRange(0, 0));
            if (queued) {
                CjguiStampPointerPositionOnQueuedInteraction(self.session,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER, layerNode.index, point);
                CjguiStampPointerModifiersOnQueuedInteraction(self.session,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER, layerNode.index);
            }
            // On a full FIFO, the native overflow notice is the only accepted
            // result; never leak this same press through to selection/focus.
            return;
        }
    }
    CjguiMacPointerPresentationScope previous = CjguiEnterPointerPresentationScope(event, point);
    @try { [self mouseDownAtPoint:point]; }
    @finally { gCjguiPointerPresentationScope = previous; }
    CJGuiInternalComposableSceneNode *node=[self nodeAtPoint:point];
    if (node && self.pressedNodeId==node.node.nodeId &&
        [self dataTransferItemForNode:node role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE]) {
        self.dataTransferSourceMouseDownEvent=event;
    }
}
- (void)mouseDownAtPoint:(NSPoint)point {
    CJGuiInternalSession *ctx=self.session;
    if(ctx.ownerSelectionHandoff)CjguiRetireOwnerHandoff(ctx,ctx.ownerSelectionHandoff,"new_pointer_choice");
    BOOL outer=ctx.physicalProducerDepth==0;
    NSUInteger first=ctx.pendingInteractions.count;
    uint64_t generation=ctx.sessionGeneration,scene=ctx.composableSceneVersion;
    uint64_t binding=ctx.ownedTextSessionBindingEpoch,dequeue=ctx.inputDequeueSerial;
    if (outer) {
        ctx.physicalProducerContaminated=NO;
        ctx.physicalProducerTerminal=nil;
        ctx.physicalProducerNonce=ctx.nextActivationPairNonce==UINT64_MAX ? 0 : ++ctx.nextActivationPairNonce;
    } else { ctx.physicalProducerContaminated=YES; }
    uint64_t nonce=ctx.physicalProducerNonce;
    CjguiSelectionTransferCapsule *installed=ctx.selectionTransferCapsule;
    // AppKit may already have moved its responder by the time a real
    // mouseDown arrives here. The exact committed B receipt proves the old
    // installation. It does not authorize input after the responder changes.
    CjguiInternalSelectionTransferReceipt originalReceipt={0};
    BOOL canReplaceInstalledFocus=outer && nonce && installed.candidateSceneTransfer &&
        installed.ownerHandoff && installed.transferId==ctx.selectionReceiptTransferId &&
        installed.bSceneVersion==scene && self.window==ctx.window && self.window.isKeyWindow &&
        cjgui_internal_renderer_candidate_selection_receipt(ctx.rendererSessionToken,
            scene,installed.transferId,&originalReceipt)==CJGUI_INTERNAL_RENDERER_OK &&
        originalReceipt.firstResponder && originalReceipt.bindingEpoch==binding;
    ctx.physicalProducerDepth++;
    @try {
        [self updateHoverAtPoint:point];
        CjguiMacPointerPresentationEvent origin = CjguiPointerPresentationForQueuedPoint(
            ctx, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN, point);
        CJGuiInternalComposableSceneNode *node=[self primaryDownNodeAtPoint:point presentation:&origin];
        if (node) {
            self.lastPointerDownPoint=point;
            uint64_t priorScene = gCjguiPointerPresentationScope.event.primaryDownScene;
            gCjguiPointerPresentationScope.event.primaryDownScene = origin.primaryDownScene;
            @try { [self mouseDownForNode:node atPoint:point]; }
            @finally { gCjguiPointerPresentationScope.event.primaryDownScene = priorScene; }
            CjguiStampPointerPositionOnRecentQueuedInteraction(ctx,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS,node.index,point,first);
            if (canReplaceInstalledFocus && !ctx.physicalProducerContaminated &&
                ctx.selectionTransferCapsule==installed && ctx.sessionGeneration==generation &&
                ctx.composableSceneVersion==scene && ctx.inputDequeueSerial==dequeue &&
                self.window.firstResponder==self && [self activeFocusableNode]==node) {
                for (NSUInteger index=first;index<ctx.pendingInteractions.count;index++) {
                    CJGuiInternalQueuedInteraction *focus=ctx.pendingInteractions[index];
                    if (focus.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS &&
                        focus.physicalProducerNonce==nonce && focus.recordIndex==node.index &&
                        focus.hasPrecisePointer) {
                        installed.supersedingPointerFocus=focus;
                        break;
                    }
                }
            }
        } else { [self clearDraggingSelection]; }
    } @catch (NSException *exception) {
        ctx.physicalProducerContaminated=YES;
        @throw;
    } @finally {
        if (outer) CjguiSealPhysicalPressPrefix(ctx,first,nonce,generation,scene,binding,dequeue);
        ctx.physicalProducerDepth--;
        if (outer) { ctx.physicalProducerTerminal=nil;ctx.physicalProducerNonce=0; }
    }
}
- (void)rightMouseDown:(NSEvent *)event {
    CjguiRetireContextMenuReturn(self.session,self.session.modalExitInput,"independent_context_menu");
    CjguiRetireContextMenuReturn(self.session,self.session.contextMenuHandoffReturn,"independent_context_menu");
    if (CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0))) return;
    if (self.session.physicalProducerDepth) self.session.physicalProducerContaminated=YES;
    // A context-menu request is an intent only. Keep the currently accepted
    // selection/focus untouched and stamp the same copied identity and
    // pointer coordinates used by the bounded composable interaction FIFO.
    self.session.pointerModifierFlags = (int64_t)event.modifierFlags;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    CJGuiInternalComposableSceneNode *node = [self nodeAtPoint:point];
    if (!node) return;
    (void)CjguiEnqueueComposableCapturedPointerInteraction(self.session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST, node, point, 0);
}
// Distance past the viewport edge -> scroll points for ONE drag event.
// Same shape as Zed's `scale_vertical_mouse_autoscroll_delta`
// (crates/editor/src/element/mouse.rs) produces a row delta: scroll.rs adds it
// to ScrollAnchor's display-row position. Convert with the current line height
// at each CJGUI point-based viewport call, preserving this capped speed curve.
static CGFloat CjguiDragEdgeScrollRows(CGFloat distance) {
    if (distance <= 0.0) return 0.0;
    return MIN(pow(distance, 1.2) / 100.0, 3.0);
}


- (void)mouseDragged:(NSEvent *)event {
    CjguiOwnedPointerTrace(self.session,event,"overlay_entry",NO);
    // Discriminating record: did the event arrive at all, and which branch owns
    // it? Only meaningful under CJGUI_DRAG_EDGE_TRACE.
    if (getenv("CJGUI_DRAG_EDGE_TRACE")) {
        NSPoint tracePoint = [self convertPoint:event.locationInWindow fromView:nil];
        fprintf(stderr, "CJGUI_DRAG_EVENT y=%.2f capture=%d pressed=%llu dragging=%llu\n",
            tracePoint.y, (int)self.pointerCaptureActive,
            (unsigned long long)self.pressedNodeId, (unsigned long long)self.draggingNodeId);
    }
    BOOL deferred=CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0));
    CjguiOwnedPointerTrace(self.session,event,"overlay_defer_result",deferred);
    if (deferred) return;
    if (self.session.physicalProducerDepth) self.session.physicalProducerContaminated=YES;
    CjguiTraceWindowInputGeometry(self.session, "overlay_drag", event);
    self.session.pointerModifierFlags = (int64_t)event.modifierFlags;
    if (self.pointerCaptureActive) {
        NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
        CjguiMacPointerPresentationScope previous = CjguiEnterPointerPresentationScope(event, point);
        @try { (void)[self updatePointerCaptureAtPoint:point]; }
        @finally { gCjguiPointerPresentationScope = previous; }
        return;
    }
    if (self.pressedNodeId != 0) {
        NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
        [self updateHoverAtPoint:point];
        CJGuiInternalComposableSceneNode *pressed = [self pressedPressableNode];
        if (pressed && [self dataTransferItemForNode:pressed role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE] &&
            hypot(point.x - self.pressedX, point.y - self.pressedY) >= 3.0 &&
            [self beginDataTransferDragForNode:pressed event:event]) {
            return;
        }
        CJGuiInternalComposableSceneNode *hit = [self nodeAtPoint:point];
        if (pressed && (!hit || hit.node.nodeId != pressed.node.nodeId || hit.node.resourceId != pressed.node.resourceId ||
            hit.node.nodeKind != pressed.node.nodeKind)) [self cancelPressAtPoint:point];
        return;
    }
    self.installedSourcePointerDown = nil;
    if (self.draggingNodeId == 0 || self.activeNodeIndex == NSNotFound) return;
    CJGuiInternalComposableSceneNode *node = nil;
    // Match id/resource/kind only. Matching the ORIGINAL projectionVersion made
    // the drag clear itself after its own first update: the selection update
    // publishes a new projection, so the node captured at mouseDown no longer
    // exists (measured on the normal consumer: 48 of 50 drag events arrived with
    // dragging=0, and the clear came from this identity check).
    for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
        if (candidate.node.nodeId == self.draggingNodeId &&
            candidate.node.resourceId == self.draggingNodeResourceId &&
            candidate.node.nodeKind == self.draggingNodeKind) {
            node = candidate; break;
        }
    }
    if (!node || node.node.nodeId != self.activeNodeId || node.node.resourceId != self.activeNodeResourceId ||
        node.node.nodeKind != self.activeNodeKind) {
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_DRAG_CLEAR site=identity_mismatch found=%d node=%llu active=%llu kind=%u active_kind=%u\n",
                node != nil, (unsigned long long)(node ? node.node.nodeId : 0),
                (unsigned long long)self.activeNodeId,
                (unsigned)(node ? node.node.nodeKind : 0), (unsigned)self.activeNodeKind);
        [self clearDraggingSelection]; return;
    }
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    // Same update as the residence tick; see continueActiveTextDragForNode:.
    (void)[self continueActiveTextDragForNode:node atPoint:point];
}
/// The active text-drag update, expressed once so the drag EVENT and the residence TICK run the
/// same code: extend the selection at the (clamped) point and drive the edge scroll, which preserves
/// the source anchor through `scrollActiveMultiline:` and keeps the product viewport authoritative.
/// Returns NO when the drag identity is no longer current, so the caller can clear it.
- (BOOL)continueActiveTextDragForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point {
    if (!node || node.node.nodeId != self.activeNodeId || node.node.resourceId != self.activeNodeResourceId ||
        node.node.nodeKind != self.activeNodeKind) return NO;
    // Edge auto-scroll. A selection drag that leaves the visible text area must
    // keep extending instead of stopping at the boundary: without this a drag can
    // never reach past one viewport, so "select the page and delete" can only
    // ever remove the visible part. The band is one line tall inside the visible
    // rect (Zed: min(line_height, height/3)) and the speed comes from
    // CjguiDragEdgeScrollRows converted with the current line height. The scroll goes through
    // scrollActiveMultiline: so the source anchor is preserved and the product
    // viewport stays authoritative; the update then runs at the clamped
    // in-viewport point, exactly like Zed's mouse_dragged continues the same
    // Update after applying the scroll delta.
    NSRect dragRect = CjguiComposableRect(node, self);
    NSRect dragVisible = NSIntersectionRect(dragRect, CjguiComposableVisualClipBounds(node));
    if (!NSIsEmptyRect(dragVisible)) {
        CGFloat dragLineHeight = CjguiComposableLineHeight(node.node.lineHeightPoints) > 0.0
            ? node.node.lineHeightPoints : MAX(1.0,
                [self.inputProxy.layoutManager defaultLineHeightForFont:self.inputProxy.font]);
        CGFloat dragMargin = MIN(dragLineHeight, NSHeight(dragVisible) / 3.0);
        CGFloat dragTop = NSMinY(dragVisible) + dragMargin;
        CGFloat dragBottom = NSMaxY(dragVisible) - dragMargin;
        CGFloat dragDelta = 0.0;
        if (point.y < dragTop) dragDelta = CjguiDragEdgeScrollRows(dragTop - point.y) * dragLineHeight;
        else if (point.y > dragBottom) dragDelta = -CjguiDragEdgeScrollRows(point.y - dragBottom) * dragLineHeight;
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_DRAG_EDGE point_y=%.2f top=%.2f bottom=%.2f delta=%.2f line_height=%.2f\n",
                point.y, dragTop, dragBottom, dragDelta, dragLineHeight);
        if (dragDelta != 0.0) {
            // Hold the gesture BEFORE clamping: the residence tick must keep the REAL pointer
            // position, otherwise the clamped in-viewport point would look inside the band and
            // stop the very motion it is meant to continue.
            [self armDragEdgeScrollForNode:node atPoint:point source:CJGUI_DRAG_EDGE_SOURCE_TEXT_DRAG];
            [self scrollActiveMultiline:node deltaY:dragDelta];
            // Re-run this same update at the clamped point so the selection grows
            // with the scroll instead of jumping to the extreme character.
            point.y = MIN(MAX(point.y, NSMinY(dragVisible) + 0.5), NSMaxY(dragVisible) - 0.5);
        } else {
            [self stopDragEdgeScroll];
        }
    } else {
        [self stopDragEdgeScroll];
    }
    NSUInteger character = [self characterIndexAtPoint:point forNode:node];
    NSUInteger start = MIN(self.draggingAnchor, character);
    NSUInteger end = MAX(self.draggingAnchor, character);
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, start, end);
#ifdef CJGUI_INTERNAL_TESTING
    self.testActiveTextWorkReason = CjguiInternalTextWorkReasonSelectionCaret;
#endif
    [self refreshGpuTextForActiveInput];
    CJGuiInternalSession *ctx = self.session;
    NSRange selection = self.inputProxy.selectedRange;
    BOOL reverseSourceDrag = character < self.draggingAnchor && selection.length > 0 &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        node.node.nodeId == ctx.ownedTextSourceNodeId &&
        node.node.resourceId == ctx.ownedTextSourceResourceId &&
        [ctx.window isKeyWindow] && CjguiInstalledRangeBasisMatchesActual(ctx, self);
    // NSRange remains ordered for TextKit and the event's existing consumers.
    // Only this native drag stipulates which endpoint is the semantic anchor.
    uint32_t kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED;
    if (CjguiEnqueueComposableInteraction(ctx, kind, node.index,
        reverseSourceDrag ? @"native_source_drag_reverse" : @"", selection)) {
        CjguiStampPointerPositionOnQueuedInteraction(ctx, kind, node.index, point);
        CjguiStampPointerModifiersOnQueuedInteraction(ctx, kind, node.index);
    }
    [self setNeedsDisplay:YES];
    return YES;
}


- (void)mouseUp:(NSEvent *)event {
    CjguiOwnedPointerTrace(self.session,event,"overlay_entry",NO);
    BOOL deferred=CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0));
    CjguiOwnedPointerTrace(self.session,event,"overlay_defer_result",deferred);
    if (deferred) return;
    if (self.session.physicalProducerDepth) self.session.physicalProducerContaminated=YES;
    CjguiTraceWindowInputGeometry(self.session, "overlay_up", event);
    self.session.pointerModifierFlags = (int64_t)event.modifierFlags;
    if (self.pointerCaptureActive) {
        NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
        CjguiMacPointerPresentationScope previous = CjguiEnterPointerPresentationScope(event, point);
        @try { [self endPointerCaptureAtPoint:point cancelled:NO]; }
        @finally { gCjguiPointerPresentationScope = previous; }
        return;
    }
    if (self.pressedNodeId != 0) {
        NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
        [self updateHoverAtPoint:point];
        [self completePressAtPoint:point originalUp:event];
        return;
    }
    [self finishInstalledSourceClickAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    [self clearDraggingSelection];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverTrackingArea) {
        [self removeTrackingArea:self.hoverTrackingArea];
        self.hoverTrackingArea = nil;
    }
    // NSTrackingMouseMoved delivers mouse-moved events to THIS owner directly,
    // and NSTrackingInVisibleRect keeps the area in step with the bounds. This
    // is what makes hover enter/leave observable without a press.
    NSTrackingAreaOptions options = NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
        NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect;
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil];
    [self addTrackingArea:area];
    self.hoverTrackingArea = area;
    if (self.window) {
        self.window.acceptsMouseMovedEvents = YES;
    }
}
- (void)mouseMoved:(NSEvent *)event {
    if (self.session.physicalProducerDepth) self.session.physicalProducerContaminated=YES;
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}
- (void)mouseEntered:(NSEvent *)event {
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}
- (void)mouseExited:(NSEvent *)event {
    // Leaving the visible area must retire hover without a press, so a UI-only
    // consumer observes HOVER_LEAVE, not only HOVER_ENTER.
    [self clearHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}
- (void)scrollWheel:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    CjguiDetachedSourceReading *reading = [self currentDetachedSourceReading];
    if (reading && NSPointInRect(point, reading.frame)) {
        if (!reading.clickSequence && isfinite(event.scrollingDeltaY)) {
            reading.pressed = NO;
            [reading scrollToReadingOffset:NSMinY(reading.contentView.bounds) - event.scrollingDeltaY];
        }
        return;
    }
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion) { active = node; break; }
    }
    CJGuiInternalComposableSceneNode *hit = [self nodeAtPoint:point];
    if (hit && hit.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        (!active || active.node.nodeId != hit.node.nodeId || active.node.resourceId != hit.node.resourceId)) {
        [self focusNode:hit enqueue:YES];
        active = hit;
    }
    if (active && active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        NSPointInRect(point, CjguiComposableRect(active, self)) &&
        CjguiPointInComposableNodeClip(point, active, self)) {
        [self scrollActiveMultiline:active deltaY:event.scrollingDeltaY];
        return;
    }
    [self routeScrollAtPoint:point event:event];
}
