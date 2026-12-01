// Active multiline layout, glyph tiles, and derived decoration.

- (void)scrollActiveMultiline:(CJGuiInternalComposableSceneNode *)node deltaY:(CGFloat)deltaY {
    if (!node || deltaY == 0.0) return;
    CGFloat traceBefore = [self multilineScrollOffsetForNode:node];
    [self positionInputProxyForNode:node];
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    NSRect rect = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    CGFloat next = MAX(0.0, [self multilineScrollOffsetForNode:node] - deltaY);
    if (self.activeTextHasExactContentHeight) {
        CGFloat maximum = MAX(0.0, self.activeTextKnownContentHeight - NSHeight(rect));
        next = MIN(maximum, next);
    }
    // Request only the viewport the wheel is moving into. With non-contiguous
    // layout TextKit may expand this range, but it is not a request for the
    // whole text container. An empty result is the explicit "past known end"
    // case where exact extent is required to clamp correctly.
    [self ensureActiveLayoutForBoundingRect:NSMakeRect(0.0, next, NSWidth(rect), NSHeight(rect))
                                  container:container layoutManager:layoutManager];
    NSRange visible = [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:
                       NSMakeRect(0.0, next, NSWidth(rect), NSHeight(rect)) inTextContainer:container];
    if (visible.location == NSNotFound || visible.length == 0) {
        [self ensureActiveFullLayoutForContainer:container layoutManager:layoutManager];
        self.activeTextKnownContentHeight = [layoutManager usedRectForTextContainer:container].size.height;
        self.activeTextHasExactContentHeight = YES;
        CGFloat maximum = MAX(0.0, self.activeTextKnownContentHeight - NSHeight(rect));
        next = MIN(maximum, next);
        visible = [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:
                   NSMakeRect(0.0, next, NSWidth(rect), NSHeight(rect)) inTextContainer:container];
    }
    [self setMultilineScrollOffset:next forNode:node];
    if (getenv("CJGUI_DRAG_EDGE_TRACE"))
        fprintf(stderr, "CJGUI_TEXT_SCROLL node=%llu from=%.2f to=%.2f delta=%.2f moved=%d\n",
            (unsigned long long)node.node.nodeId, traceBefore, next, deltaY, next != traceBefore);
    if (visible.location != NSNotFound && visible.length > 0) {
        NSUInteger character = [layoutManager characterIndexForGlyphAtIndex:visible.location];
        NSRect line = [self activeLineFragmentForGlyph:visible.location layoutManager:layoutManager];
        self.activeTextHasScrollAnchor = YES;
        self.activeTextScrollAnchorCharacter = character;
        self.activeTextScrollAnchorViewportOffset = NSMinY(line) - next;
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.testActiveTextWorkReason = CjguiInternalTextWorkReasonVisibleTileScroll;
#endif
    [self refreshGpuTextForActiveInput];
    [self setNeedsDisplay:YES];
    if (!self.activeTextTexturePreparationFailed) [self scheduleAcceptedScenePresent];
}
- (BOOL)readOwnedMultilineViewportForNode:(CJGuiInternalComposableSceneNode *)node
    offset:(double *)offset extent:(double *)extent content:(double *)content {
    if (self.sourceInputParked || self.inputProxy.hasMarkedText || self.compositionTerminalInFlight ||
        ![self.inputProxy.string isEqualToString:node.value]) return NO;
    NSRect rect = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    if (NSWidth(rect) <= 0.0 || NSHeight(rect) <= 0.0) return NO;
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    if (!layoutManager || !container || fabs(container.containerSize.width - NSWidth(rect)) >= 0.001) return NO;
    if (!self.activeTextHasExactContentHeight) {
        [self ensureActiveFullLayoutForContainer:container layoutManager:layoutManager];
        self.activeTextKnownContentHeight = [layoutManager usedRectForTextContainer:container].size.height;
        self.activeTextHasExactContentHeight = YES;
    }
    *offset = [self multilineScrollOffsetForNode:node];
    *extent = NSHeight(rect);
    *content = MAX(*extent, self.activeTextKnownContentHeight);
    return YES;
}
- (void)revealActiveMultilineCaret:(CJGuiInternalComposableSceneNode *)node {
    NSUInteger length = self.inputProxy.string.length;
    [self revealActiveMultilineCharacterAtLocation:MIN(self.inputProxy.selectedRange.location, length) forNode:node];
}
- (void)revealActiveMultilineCharacterAtLocation:(NSUInteger)requestedLocation forNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node || node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    [self positionInputProxyForNode:node];
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    NSUInteger length = self.inputProxy.string.length;
    NSUInteger location = MIN(requestedLocation, length);
    if (length == 0) {
        [self setMultilineScrollOffset:0.0 forNode:node];
        self.activeTextHasScrollAnchor = YES;
        self.activeTextScrollAnchorCharacter = 0;
        self.activeTextScrollAnchorViewportOffset = 0.0;
#ifdef CJGUI_INTERNAL_TESTING
        self.activeTextLayoutTrace.revealMicros += CjguiMonotonicMicros() - started;
#endif
        return;
    }
    NSUInteger character = location >= length ? length - 1 : location;
    [self ensureActiveLayoutForCharacterRange:NSMakeRange(character, 1) layoutManager:layoutManager];
    NSUInteger glyph = [self activeGlyphIndexForCharacter:character layoutManager:layoutManager];
    NSRect glyphRect = location == length && layoutManager.extraLineFragmentTextContainer == container &&
        !NSIsEmptyRect(layoutManager.extraLineFragmentRect) ? layoutManager.extraLineFragmentRect :
        [self activeLineFragmentForGlyph:glyph layoutManager:layoutManager];
    NSRect textRect = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    CGFloat scroll = [self multilineScrollOffsetForNode:node];
    if (NSMinY(glyphRect) < scroll) scroll = NSMinY(glyphRect);
    if (NSMaxY(glyphRect) > scroll + NSHeight(textRect)) {
        scroll = NSMaxY(glyphRect) - NSHeight(textRect);
    }
    if (self.activeTextHasExactContentHeight) {
        CGFloat maximum = MAX(0.0, self.activeTextKnownContentHeight - NSHeight(textRect));
        scroll = MIN(maximum, scroll);
    }
    scroll = MAX(0.0, scroll);
    [self setMultilineScrollOffset:scroll forNode:node];
    self.activeTextHasScrollAnchor = YES;
    self.activeTextScrollAnchorCharacter = character;
    self.activeTextScrollAnchorViewportOffset = NSMinY(glyphRect) - scroll;
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace.revealMicros += CjguiMonotonicMicros() - started;
#endif
}
- (void)updateActiveSingleLineTextDecorationsForNode:(CJGuiInternalComposableSceneNode *)node
                                           displayText:(NSString *)displayText
                                             selection:(NSRange)selection
                                           markedRange:(NSRange)markedRange
                                           drawsCaret:(BOOL)drawsCaret {
    CjguiClearComposableTextDecorations(node);
    if (!node || displayText.length == 0) return;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: CjguiComposableFont(node),
                                  NSParagraphStyleAttributeName: paragraph }, node);
    NSRect bounds = CjguiComposableRect(node, self);
    NSRect textRect = NSInsetRect(bounds, 7.0, 6.0);
    NSMutableArray<NSValue *> *selectionRects = [NSMutableArray array];
    if (selection.location != NSNotFound) {
        NSUInteger start = MIN(selection.location, displayText.length);
        NSUInteger end = MIN(NSMaxRange(selection), displayText.length);
        CGFloat before = [[displayText substringToIndex:start] sizeWithAttributes:attributes].width;
        if (end > start) {
            CGFloat selected = [[displayText substringWithRange:NSMakeRange(start, end - start)] sizeWithAttributes:attributes].width;
            [selectionRects addObject:[NSValue valueWithRect:NSMakeRect(NSMinX(textRect) + before, NSMinY(textRect),
                                                                  MAX(1.0, selected), NSHeight(textRect))]];
        } else if (drawsCaret) {
            node.textCaretRect = NSMakeRect(NSMinX(textRect) + before, NSMinY(textRect) + 2.0, 1.0,
                                             MAX(1.0, NSHeight(textRect) - 4.0));
        }
    }
    node.textSelectionRects = selectionRects;
    if (markedRange.location == NSNotFound || markedRange.length == 0) return;
    NSUInteger markedStart = MIN(markedRange.location, displayText.length);
    NSUInteger markedEnd = MIN(NSMaxRange(markedRange), displayText.length);
    if (markedEnd <= markedStart) return;
    CGFloat before = [[displayText substringToIndex:markedStart] sizeWithAttributes:attributes].width;
    CGFloat marked = [[displayText substringWithRange:NSMakeRange(markedStart, markedEnd - markedStart)] sizeWithAttributes:attributes].width;
    node.textMarkedRects = @[ [NSValue valueWithRect:NSMakeRect(NSMinX(textRect) + before, NSMaxY(textRect) - 1.0,
                                                               MAX(1.0, marked), 1.0)] ];
}
- (BOOL)refreshInstalledSourceSelectionDecorationsForCurrentNode {
    CJGuiInternalSession *ctx = self.session;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!ctx || !basis || !basis.active || basis.chainClosed || !basis.hasReceipt ||
        !basis.selectionTransferId) return NO;
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
            node.node.nodeKind == self.activeNodeKind && node.index == self.activeNodeIndex &&
            node.node.projectionVersion == self.activeProjectionVersion) {
            active = node;
            break;
        }
    }
    // A newer accepted projection is the owner's current global selection
    // statement. Retire only geometry tagged as transient output of this
    // transfer. The new scene's immutable declaration and owner caret win.
    if (!active || ctx.composableSceneVersion <= basis.candidate.installedSceneVersion ||
        active.node.nodeId != basis.candidate.nodeId || active.node.resourceId != basis.candidate.resourceId ||
        self.installedSourceSelectionGeometryTransferId != basis.selectionTransferId) return YES;
    NSData *nodeBody = [(active.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                               allowLossyConversion:NO];
    NSData *proxyBody = [self.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
                                                 allowLossyConversion:NO];
    BOOL sameReceipt = ctx.sessionGeneration == basis.candidate.rendererSessionGeneration &&
        ctx.ownedTextSessionBindingEpoch == basis.candidate.bindingEpoch &&
        ctx.installedRangeObservedAckVersion == basis.candidate.ownerVersion &&
        ctx.installedRangeProxyGeneration == basis.proxyGeneration && basis.proxy == self.inputProxy &&
        self.installedRangeSelectionRevision == basis.selectionRevision &&
        CjguiInstalledRangeBasisMatchesActual(ctx, self) && nodeBody && proxyBody &&
        [nodeBody isEqualToData:proxyBody];
    if (!sameReceipt) return YES;
    // refreshGpuTextForActiveInput runs before this retirement. For an
    // editable source it has already replaced the transient transfer output
    // with current-proxy geometry, whose transfer tag is zero. Retire only
    // decorations still owned by this transfer; never erase that fresh caret
    // or selection after the accepted scene has published it.
    if (active.textSelectionTransferId == basis.selectionTransferId) {
        active.textSelectionRects = @[];
        active.textSelectionTransferId = 0;
        if (!active.textCaretIsDeclared) active.textCaretRect = NSZeroRect;
    }
    self.installedSourceSelectionGeometryTransferId = 0;
    [self setNeedsDisplay:YES];
    [self scheduleAcceptedScenePresent];
    return YES;
}
- (BOOL)prepareSourceSelectionGeometryForNode:(CJGuiInternalComposableSceneNode *)node
                                          layout:(CjguiPreparedTextNodeLayout *)layout
                                           proxy:(NSTextView *)proxy
                                       selection:(NSRange)selection
                                   selectionRects:(NSArray<NSValue *> **)outRects
                                            caret:(NSRect *)outCaret {
    if (outRects) *outRects = nil;
    if (outCaret) *outCaret = NSZeroRect;
    CJGuiInternalSession *ctx = self.session;
    if (!ctx || !ctx.view || !node || !proxy ||
        !CjguiComposableNodeHasGpuText(node.node.nodeKind) ||
        node.node.projectionVersion != self.activeProjectionVersion ||
        node.index >= ctx.view.composableNodes.count || ctx.view.composableNodes[node.index] != node ||
        node.node.nodeId != self.activeNodeId || node.node.resourceId != self.activeNodeResourceId ||
        node.node.nodeKind != self.activeNodeKind ||
        !NSEqualRanges(proxy.selectedRange, selection) || proxy.hasMarkedText ||
        ![proxy.string isEqualToString:node.value ?: @""]) {
        const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
        if (trace && strcmp(trace, "1") == 0)
            fprintf(stderr, "CJGUI_SELECTION_GEOMETRY reject=accepted-node-or-proxy-identity\n");
        return NO;
    }
    return CjguiBuildAcceptedTextSelectionGeometry(NULL, node, layout, proxy, selection, outRects, outCaret, NO);
}
- (void)applyDeclaredInputCaretToNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node || !self.hasDeclaredInputCaret) return;
    if (self.declaredInputCaretNodeId != (int64_t)node.node.nodeId) return;
    if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) return;
    NSRect rect = CjguiComposableRect(node, self);
    NSRect clip = NSIntersectionRect(rect, CjguiComposableClipBounds(node));
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect visibleTextRect = NSIntersectionRect(NSInsetRect(rect, 7.0, verticalInset), clip);
    if (NSIsEmptyRect(visibleTextRect)) return;
    // The declaration is in the node's own accepted-layout space (the prepared layout is
    // built from a (0,0,w,h) box inset by 7/verticalInset); decorations are view space.
    NSRect declared = self.declaredInputCaretRect;
    NSRect caret = NSMakeRect(NSMinX(rect) + NSMinX(declared), NSMinY(rect) + NSMinY(declared),
                              MAX(NSWidth(declared), 1.5), NSHeight(declared));
    caret = NSIntersectionRect(caret, visibleTextRect);
    if (NSIsEmptyRect(caret)) return;
    node.textCaretRect = caret;
    node.textCaretIsDeclared = YES;
}

- (void)withdrawDeclaredInputCaret {
    int64_t withdrawnNodeId = self.declaredInputCaretNodeId;
    BOOL changed = self.hasDeclaredInputCaret;
    self.hasDeclaredInputCaret = NO;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if ((int64_t)node.node.nodeId != withdrawnNodeId || !node.textCaretIsDeclared) continue;
        CjguiClearComposableTextDecorations(node);
        changed = YES;
        BOOL isActive = node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion;
        if (!isActive) continue;
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [self updateActiveMultilineTextDecorationsForNode:node];
        } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
            // A presentation TEXT node is the CONSUMER's own drawing surface: the product renders
            // its document body as these nodes and re-declares its caret every turn. Withdrawing
            // the declaration therefore means "no caret now" -- document switch, source-map
            // handoff, or accepted geometry not yet available for the new content version.
            //
            // Deriving a caret here from the single-line fallback was wrong twice: the height came
            // from the WHOLE NODE BOX (`NSHeight(textRect) - 4`) and the x from a single-line
            // measurement of the prefix. Measured on a wrapped presentation node (180x160,
            // 8 visual lines, one line ~14pt) the withdrawn rect was `141.06,8,1,144` -- a 144pt
            // bar, which is the user-visible "caret becomes abnormally long after delete". The
            // framework must not invent geometry the consumer just withdrew; a plain text input
            // still gets its framework caret from the decoration pass, and a consumer that never
            // declares is untouched because this whole path requires a prior declaration.
            // The decorations were already cleared above, so the bar is hidden until the consumer
            // declares the accepted-layout bar again.
        } else {
            NSString *value = self.inputProxy.string ?: @"";
            [self updateActiveSingleLineTextDecorationsForNode:node displayText:value
                selection:self.inputProxy.selectedRange markedRange:self.inputProxy.markedRange drawsCaret:YES];
        }
    }
    if ([self caretBlinkTarget]) {
        [self applyCaretBlinkPaintState];
        [self scheduleCaretBlink];
    } else {
        [self stopCaretBlink];
    }
    if (changed) {
        [self setNeedsDisplay:YES];
        [self scheduleAcceptedScenePresent];
    }
}

- (void)updateActiveMultilineTextDecorationsForNode:(CJGuiInternalComposableSceneNode *)node {
    CjguiClearComposableTextDecorations(node);
    if (!node || node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return;
    NSRect rect = CjguiComposableRect(node, self);
    NSRect clip = NSIntersectionRect(rect, CjguiComposableClipBounds(node));
    NSRect contentRect = NSInsetRect(rect, 7.0, 6.0);
    NSRect visibleTextRect = NSIntersectionRect(contentRect, clip);
    if (NSIsEmptyRect(visibleTextRect)) return;
    NSString *value = self.inputProxy.string ?: @"";
    self.inputProxy.textContainer.maximumNumberOfLines = 0;
    self.inputProxy.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
    NSLayoutManager *layoutManager = self.inputProxy.layoutManager;
    NSTextContainer *container = self.inputProxy.textContainer;
    container.containerSize = NSMakeSize(NSWidth(contentRect), CGFLOAT_MAX);
    container.widthTracksTextView = NO;
    if (self.activeTextLayoutNeedsVisibleGlyphs && value.length > 0) {
        NSUInteger location = MIN(self.inputProxy.selectedRange.location, value.length);
        NSUInteger character = location >= value.length ? value.length - 1 : location;
        [layoutManager ensureGlyphsForCharacterRange:NSMakeRange(character, 1)];
        self.activeTextLayoutNeedsVisibleGlyphs = NO;
    }
    if (self.activeTextHasScrollAnchor && value.length > 0) {
        NSUInteger anchor = MIN(self.activeTextScrollAnchorCharacter, value.length - 1);
        [self ensureActiveLayoutForCharacterRange:NSMakeRange(anchor, 1) layoutManager:layoutManager];
        NSUInteger anchorGlyph = [self activeGlyphIndexForCharacter:anchor layoutManager:layoutManager];
        NSRect anchorLine = [self activeLineFragmentForGlyph:anchorGlyph layoutManager:layoutManager];
        [self setMultilineScrollOffset:MAX(0.0, NSMinY(anchorLine) - self.activeTextScrollAnchorViewportOffset)
                              forNode:node];
    }
    CGFloat maximumScroll = value.length == 0 ? 0.0 : (self.activeTextHasExactContentHeight
        ? MAX(0.0, self.activeTextKnownContentHeight - NSHeight(contentRect)) : CGFLOAT_MAX);
    CGFloat scroll = MAX(0.0, [self multilineScrollOffsetForNode:node]);
    if (maximumScroll != CGFLOAT_MAX) scroll = MIN(maximumScroll, scroll);
    [self setMultilineScrollOffset:scroll forNode:node];
    NSRect visibleLayoutRect = NSMakeRect(NSMinX(visibleTextRect) - NSMinX(contentRect),
        scroll + NSMinY(visibleTextRect) - NSMinY(contentRect),
        NSWidth(visibleTextRect), NSHeight(visibleTextRect));
    [self ensureActiveLayoutForBoundingRect:visibleLayoutRect container:container layoutManager:layoutManager];
    NSRange visibleGlyphs = [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:visibleLayoutRect
                                                                      inTextContainer:container];
    if (visibleGlyphs.location == NSNotFound) visibleGlyphs = NSMakeRange(0, 0);
    self.activeTextVisibleParagraphEnd = 0;
    if (visibleGlyphs.length > 0 && value.length > 0) {
        NSRange visibleCharacters = [layoutManager characterRangeForGlyphRange:visibleGlyphs actualGlyphRange:NULL];
        if (visibleCharacters.length > 0) {
            NSUInteger lastCharacter = MIN(value.length - 1, NSMaxRange(visibleCharacters) - 1);
            self.activeTextVisibleParagraphEnd = NSMaxRange([value paragraphRangeForRange:NSMakeRange(lastCharacter, 0)]);
        }
    }
    if (maximumScroll != CGFLOAT_MAX && maximumScroll > 0.0) {
        CGFloat trackHeight = MAX(12.0, NSHeight(contentRect) - 4.0);
        CGFloat thumbHeight = MAX(14.0, trackHeight * NSHeight(contentRect) / (maximumScroll + NSHeight(contentRect)));
        CGFloat thumbY = NSMinY(contentRect) + 2.0 + (trackHeight - thumbHeight) * scroll / maximumScroll;
        node.textScrollbarRect = NSIntersectionRect(NSMakeRect(NSMaxX(contentRect) - 3.0, thumbY, 2.0, thumbHeight), visibleTextRect);
    }
    NSPoint origin = NSMakePoint(NSMinX(contentRect), NSMinY(contentRect) - scroll);
    NSRange selection = self.inputProxy.selectedRange;
    selection.location = MIN(selection.location, value.length);
    selection.length = MIN(selection.length, value.length - selection.location);
    if (selection.length > 0 && visibleGlyphs.length > 0) {
        NSRange visibleCharacters = [layoutManager characterRangeForGlyphRange:visibleGlyphs actualGlyphRange:NULL];
        NSRange selectedCharacters = NSIntersectionRange(selection, visibleCharacters);
        if (selectedCharacters.length > 0) {
            NSRange selectionGlyphs = [layoutManager glyphRangeForCharacterRange:selectedCharacters actualCharacterRange:NULL];
            NSMutableArray<NSValue *> *selectionRects = [NSMutableArray array];
            [layoutManager enumerateLineFragmentsForGlyphRange:selectionGlyphs usingBlock:^(NSRect lineRect, NSRect usedRect,
                                                                                              NSTextContainer *lineContainer,
                                                                                              NSRange lineGlyphRange, BOOL *stop) {
                (void)lineRect; (void)usedRect; (void)lineContainer; (void)stop;
                NSRange intersection = NSIntersectionRange(lineGlyphRange, selectionGlyphs);
                if (intersection.length == 0) return;
                NSRect selected = [layoutManager boundingRectForGlyphRange:intersection inTextContainer:container];
                selected.origin.x += origin.x; selected.origin.y += origin.y;
                selected = NSIntersectionRect(selected, visibleTextRect);
                if (!NSIsEmptyRect(selected)) [selectionRects addObject:[NSValue valueWithRect:selected]];
            }];
            node.textSelectionRects = selectionRects;
        }
    }
    // Marked text is system composition state, not a second text resource.
    // Its underline follows the same visible TextKit fragments as selection
    // geometry, preserving preedit feedback without another body texture.
    NSRange markedRange = self.inputProxy.markedRange;
    if (markedRange.location != NSNotFound && markedRange.length > 0 && visibleGlyphs.length > 0) {
        markedRange.location = MIN(markedRange.location, value.length);
        markedRange.length = MIN(markedRange.length, value.length - markedRange.location);
        NSRange visibleCharacters = [layoutManager characterRangeForGlyphRange:visibleGlyphs actualGlyphRange:NULL];
        NSRange markedCharacters = NSIntersectionRange(markedRange, visibleCharacters);
        if (markedCharacters.length > 0) {
            NSRange markedGlyphs = [layoutManager glyphRangeForCharacterRange:markedCharacters actualCharacterRange:NULL];
            NSMutableArray<NSValue *> *markedRects = [NSMutableArray array];
            [layoutManager enumerateLineFragmentsForGlyphRange:markedGlyphs usingBlock:^(NSRect lineRect, NSRect usedRect,
                                                                                           NSTextContainer *lineContainer,
                                                                                           NSRange lineGlyphRange, BOOL *stop) {
                (void)lineRect; (void)usedRect; (void)lineContainer; (void)stop;
                NSRange intersection = NSIntersectionRange(lineGlyphRange, markedGlyphs);
                if (intersection.length == 0) return;
                NSRect marked = [layoutManager boundingRectForGlyphRange:intersection inTextContainer:container];
                marked.origin.x += origin.x; marked.origin.y += origin.y;
                marked = NSIntersectionRect(marked, visibleTextRect);
                if (NSIsEmptyRect(marked)) return;
                marked.origin.y = NSMaxY(marked) - 1.0;
                marked.size.height = 1.0;
                [markedRects addObject:[NSValue valueWithRect:marked]];
            }];
            node.textMarkedRects = markedRects;
        }
    }
    if (selection.length != 0 ||
        (!CjguiInputProxyIsFirstResponder(self) && !self.detachedSourcePreparation)) return;
    if (value.length == 0) {
        // The current empty source still owns a caret. Use the same TextKit
        // font line as prepared empty selection geometry, never the node's
        // stretched height or the previous document's scroll position.
        NSFont *font = self.inputProxy.font ?: CjguiComposableFont(node);
        CGFloat lineHeight = CjguiComposableLineHeight(node.node.lineHeightPoints) > 0.0
            ? node.node.lineHeightPoints : [layoutManager defaultLineHeightForFont:font];
        NSRect caret = NSMakeRect(origin.x + container.lineFragmentPadding, origin.y + 2.0,
            1.5, MAX(1.0, lineHeight - 4.0));
        node.textCaretRect = NSIntersectionRect(caret, visibleTextRect);
        return;
    }
    NSUInteger location = MIN(selection.location, value.length);
    NSUInteger character = location >= value.length ? value.length - 1 : location;
    [self ensureActiveLayoutForCharacterRange:NSMakeRange(character, 1) layoutManager:layoutManager];
    NSUInteger glyph = [self activeGlyphIndexForCharacter:character layoutManager:layoutManager];
    BOOL usesExtraLine = location == value.length && layoutManager.extraLineFragmentTextContainer == container &&
        !NSIsEmptyRect(layoutManager.extraLineFragmentRect);
    NSRect line = usesExtraLine ? layoutManager.extraLineFragmentRect :
        [self activeLineFragmentForGlyph:glyph layoutManager:layoutManager];
    CGFloat caretX;
    if (usesExtraLine) {
        caretX = NSMinX(layoutManager.extraLineFragmentUsedRect);
    } else if (location == value.length) {
        caretX = CjguiMultilineTerminalInsertionX(layoutManager, value.length, glyph, line);
    } else {
        caretX = [self activeGlyphLocation:glyph layoutManager:layoutManager].x;
    }
    NSRect caret = NSMakeRect(origin.x + caretX, origin.y + NSMinY(line) + 2.0, 1.0, MAX(1.0, NSHeight(line) - 4.0));
    caret = NSIntersectionRect(caret, visibleTextRect);
    if (!NSIsEmptyRect(caret)) node.textCaretRect = caret;
}
// A sealed input painter still uses contiguous TextKit geometry. At its
// leading tiles, lay only enough of that same graph to prove coverage.
// Bounding-rect layout on a fresh manager may fill glyphs for the whole body.
static BOOL CjguiLayOutSealedRasterPrefix(CjguiPreparedTextNodeLayout *source, NSRect visible) {
    NSLayoutManager *manager = source.layoutManager;
    if (manager.allowsNonContiguousLayout) return NO;
    NSString *body = source.storage.string;
    NSUInteger limit = MIN(body.length, 4096u);
    for (;;) {
        NSUInteger next = manager.firstUnlaidCharacterIndex;
        if (next >= body.length) return YES;
        NSUInteger glyph = manager.firstUnlaidGlyphIndex;
        if (glyph > 0) {
            NSRect line = [manager lineFragmentRectForGlyphAtIndex:glyph - 1 effectiveRange:NULL
                                          withoutAdditionalLayout:YES];
            if (!NSIsEmptyRect(line) && NSMinY(line) > NSMaxY(visible)) return YES;
        }
        if (next >= limit) return NO;
        NSUInteger end = MIN(limit, next + 1024u);
        end = NSMaxRange([body rangeOfComposedCharacterSequenceAtIndex:end - 1]);
        [manager ensureLayoutForCharacterRange:NSMakeRange(next, end - next)];
        if (manager.firstUnlaidCharacterIndex <= next) return NO;
    }
}

- (void)drawMultilineNode:(CJGuiInternalComposableSceneNode *)node active:(BOOL)active
            sourceLayout:(CjguiPreparedTextNodeLayout *)sourceLayout
          outLayoutMicros:(uint64_t *)outLayoutMicros outDrawMicros:(uint64_t *)outDrawMicros
           outSaveMicros:(uint64_t *)outSaveMicros outClipMicros:(uint64_t *)outClipMicros
        outRestoreMicros:(uint64_t *)outRestoreMicros outGlyphs:(NSUInteger *)outGlyphs {
    if (outLayoutMicros) *outLayoutMicros = 0;
    if (outDrawMicros) *outDrawMicros = 0;
    if (outSaveMicros) *outSaveMicros = 0;
    if (outClipMicros) *outClipMicros = 0;
    if (outRestoreMicros) *outRestoreMicros = 0;
    if (outGlyphs) *outGlyphs = 0;
    uint64_t layoutStarted = CjguiMonotonicMicros();
    NSRect rect = CjguiComposableRect(node, self);
    NSRect clip = NSIntersectionRect(rect, CjguiComposableClipBounds(node));
    NSRect contentRect = NSInsetRect(rect, 7.0, 6.0);
    NSRect visibleTextRect = NSIntersectionRect(contentRect, clip);
    if (NSIsEmptyRect(visibleTextRect)) return;
    NSString *value = sourceLayout ? sourceLayout.storage.string : (active ? self.inputProxy.string : node.value);
    if (!value) value = @"";
    NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                              blue:node.node.textBlue alpha:1.0];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSFont *font = CjguiComposableFont(node);
    NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: font,
                                  NSForegroundColorAttributeName: textColor,
                                  NSParagraphStyleAttributeName: paragraph }, node);
    NSLayoutManager *layoutManager = nil;
    NSTextContainer *container = nil;
    CGFloat maximumScroll = 0.0;
    if (sourceLayout) {
        layoutManager = sourceLayout.layoutManager;
        container = sourceLayout.container;
        maximumScroll = CGFLOAT_MAX;
    } else if (active) {
        self.inputProxy.textContainer.maximumNumberOfLines = 0;
        self.inputProxy.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
        layoutManager = self.inputProxy.layoutManager;
        container = self.inputProxy.textContainer;
        container.containerSize = NSMakeSize(NSWidth(contentRect), CGFLOAT_MAX);
        container.widthTracksTextView = NO;
        if (self.activeTextLayoutNeedsVisibleGlyphs) {
            NSUInteger length = value.length;
            if (length > 0) {
                NSUInteger location = MIN(self.inputProxy.selectedRange.location, length);
                NSUInteger character = location >= length ? length - 1 : location;
                [layoutManager ensureGlyphsForCharacterRange:NSMakeRange(character, 1)];
            }
            self.activeTextLayoutNeedsVisibleGlyphs = NO;
        }
        // A width/style invalidation must not clamp the viewport to zero just
        // because total height has not yet been requested. Re-establish an
        // existing character anchor with a range layout query instead.
        if (self.activeTextHasScrollAnchor && value.length > 0) {
            NSUInteger anchor = MIN(self.activeTextScrollAnchorCharacter, value.length - 1);
            [self ensureActiveLayoutForCharacterRange:NSMakeRange(anchor, 1) layoutManager:layoutManager];
            NSUInteger anchorGlyph = [self activeGlyphIndexForCharacter:anchor layoutManager:layoutManager];
            NSRect anchorLine = [self activeLineFragmentForGlyph:anchorGlyph layoutManager:layoutManager];
            [self setMultilineScrollOffset:MAX(0.0, NSMinY(anchorLine) - self.activeTextScrollAnchorViewportOffset)
                                  forNode:node];
        }
        maximumScroll = self.activeTextHasExactContentHeight
            ? MAX(0.0, self.activeTextKnownContentHeight - NSHeight(contentRect)) : CGFLOAT_MAX;
    } else {
        CJGuiInternalComposableMultilineLayoutCacheEntry *entry = [self cachedMultilineLayoutForNode:node
                                                                                                  value:value
                                                                                             attributes:attributes
                                                                                           contentWidth:NSWidth(contentRect)];
        layoutManager = entry.layoutManager;
        container = entry.container;
        maximumScroll = MAX(0.0, entry.maximumScroll - NSHeight(contentRect));
    }
    CGFloat scroll = MAX(0.0, sourceLayout ? sourceLayout.sourceScroll : [self multilineScrollOffsetForNode:node]);
    if (maximumScroll != CGFLOAT_MAX) scroll = MIN(maximumScroll, scroll);
    if (getenv("CJGUI_MULTILINE_KEY_TRACE") &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        fprintf(stderr, "CJGUI_ML_DRAW node=%llu active=%d src=%d map=%.2f scroll=%.2f max=%.2f exact=%d\n",
            (unsigned long long)node.node.nodeId, (int)active, sourceLayout != nil,
            [self multilineScrollOffsetForNode:node], scroll, maximumScroll,
            (int)self.activeTextHasExactContentHeight);
    if (!sourceLayout) [self setMultilineScrollOffset:scroll forNode:node];
    // A multiline node may have the natural height of its entire bounded
    // text window. Layout and draw only the clipped viewport, translated to
    // TextKit coordinates; querying the full node height made every tile
    // enumerate offscreen glyphs again. Preserve the clipped top/left offset
    // as well as native text scroll for partially visible nodes.
    NSRect visibleLayoutRect = NSMakeRect(NSMinX(visibleTextRect) - NSMinX(contentRect),
        scroll + NSMinY(visibleTextRect) - NSMinY(contentRect),
        NSWidth(visibleTextRect), NSHeight(visibleTextRect));
    BOOL coveredBySealedPrefix = active && sourceLayout && scroll == 0.0 && value.length > 4096u &&
        CjguiLayOutSealedRasterPrefix(sourceLayout, visibleLayoutRect);
    if (active && !sourceLayout)
        [self ensureActiveLayoutForBoundingRect:visibleLayoutRect container:container layoutManager:layoutManager];
    else if (!coveredBySealedPrefix)
        [layoutManager ensureLayoutForBoundingRect:visibleLayoutRect inTextContainer:container];
    NSRange visibleGlyphs = (active && !sourceLayout) || coveredBySealedPrefix
        ? [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:visibleLayoutRect inTextContainer:container]
        : [layoutManager glyphRangeForBoundingRect:visibleLayoutRect inTextContainer:container];
    if (visibleGlyphs.location == NSNotFound) visibleGlyphs = NSMakeRange(0, 0);
    if (outLayoutMicros) *outLayoutMicros = CjguiMonotonicMicros() - layoutStarted;
    if (outGlyphs) *outGlyphs = visibleGlyphs.length;
#ifdef CJGUI_INTERNAL_TESTING
    if (active && !sourceLayout && CjguiTestVerboseGlyphDiagnosticsEnabled()) {
        NSDictionary *firstAttributes = value.length > 0 ? [self.inputProxy.textStorage attributesAtIndex:0 effectiveRange:NULL] : @{};
        NSLog(@"cjgui: multiline raster geometry node=%llu value=%lu glyphs=%lu:%lu scroll=%.2f content=%@ visible=%@ container=%@ used=%@",
              node.node.nodeId, (unsigned long)value.length, (unsigned long)visibleGlyphs.location,
              (unsigned long)visibleGlyphs.length, scroll, NSStringFromRect(contentRect),
              NSStringFromRect(visibleTextRect), NSStringFromSize(container.containerSize),
              NSStringFromRect([layoutManager usedRectForTextContainer:container]));
        NSLog(@"cjgui: multiline raster attributes font=%@ color=%@", firstAttributes[NSFontAttributeName], firstAttributes[NSForegroundColorAttributeName]);
    }
#endif
    uint64_t graphicsStarted = CjguiMonotonicMicros();
    [NSGraphicsContext saveGraphicsState];
    if (outSaveMicros) *outSaveMicros = CjguiMonotonicMicros() - graphicsStarted;
    uint64_t clipStarted = CjguiMonotonicMicros();
    CjguiClipComposableNode(node, self);
    NSRectClip(visibleTextRect);
    if (outClipMicros) *outClipMicros = CjguiMonotonicMicros() - clipStarted;
    NSPoint origin = NSMakePoint(NSMinX(contentRect), NSMinY(contentRect) - scroll);
#ifdef CJGUI_INTERNAL_TESTING
    if (active && !sourceLayout)
        CjguiLogMultilineGlyphDrawingState(node.node.nodeId, layoutManager, container, visibleGlyphs, origin, value);
#endif
    uint64_t drawStarted = CjguiMonotonicMicros();
    // TextKit paints run backgrounds separately from glyphs. Use the exact
    // visible glyph range and scrolled origin shared by the focused body.
    [layoutManager drawBackgroundForGlyphRange:visibleGlyphs atPoint:origin];
    [layoutManager drawGlyphsForGlyphRange:visibleGlyphs atPoint:origin];
    if (outDrawMicros) *outDrawMicros = CjguiMonotonicMicros() - drawStarted;
    uint64_t restoreStarted = CjguiMonotonicMicros();
    [NSGraphicsContext restoreGraphicsState];
    if (outRestoreMicros) *outRestoreMicros = CjguiMonotonicMicros() - restoreStarted;
}
- (id<MTLTexture>)rasterizeMultilineNode:(CJGuiInternalComposableSceneNode *)node
                                   active:(BOOL)active
                            sourceLayout:(CjguiPreparedTextNodeLayout *)sourceLayout
                                    scale:(CGFloat)scale
                                 tileRect:(NSRect)textureRect
                             outByteCount:(uint64_t *)outByteCount
                           outTextureRect:(NSRect *)outTextureRect
#ifdef CJGUI_INTERNAL_TESTING
                                   reason:(CjguiInternalTextWorkReason)reason
#endif
                                   {
    if (outByteCount) *outByteCount = 0;
    if (outTextureRect) *outTextureRect = NSZeroRect;
    CJGuiInternalMetalView *metalView = self.session.view;
    uint64_t rasterStarted = CjguiMonotonicMicros();
    CJGuiInternalSession *diagnosticSession = CjguiLookupSession(metalView.sessionToken);
    BOOL diagnosticTiming = diagnosticSession && diagnosticSession.diagnosticTimingEnabled;
    uint64_t diagnosticRasterStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (!metalView || !node || node.node.width <= 0 || node.node.height <= 0) return nil;
    if (NSIsEmptyRect(textureRect)) return nil;
    NSUInteger width = 0, height = 0, bytesPerRow = 0;
    uint64_t byteCount = 0;
    if (!CjguiCheckedComposableTextTextureBytes(NSWidth(textureRect), NSHeight(textureRect),
                                                scale, scale, &width, &height, &bytesPerRow, &byteCount)) return nil;
    NSMutableData *bgra = [NSMutableData dataWithLength:(NSUInteger)byteCount];
    CjguiAddTextCpuScratch(metalView, bgra ? byteCount : 0);
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = colorSpace ? CGBitmapContextCreate(bgra.mutableBytes, width, height, 8, bytesPerRow,
        colorSpace, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little) : NULL;
    if (colorSpace) CGColorSpaceRelease(colorSpace);
    NSGraphicsContext *context = bitmap ? [NSGraphicsContext graphicsContextWithCGContext:bitmap flipped:YES] : nil;
    if (!bgra || !bitmap || !context) { if (bitmap) CGContextRelease(bitmap); CjguiDropTextCpuScratch(metalView, byteCount); return nil; }
    uint64_t allocationMicros = CjguiMonotonicMicros() - rasterStarted;
    NSGraphicsContext *previousContext = NSGraphicsContext.currentContext;
    [NSGraphicsContext setCurrentContext:context];
#ifdef CJGUI_INTERNAL_TESTING
    if (CjguiTestVerboseGlyphDiagnosticsEnabled()) NSLog(@"cjgui: multiline offscreen target node=%llu bitmap=%p current=%p flipped=%d size=%lux%lu scale=%.3f",
          node.node.nodeId, bitmap, NSGraphicsContext.currentContext.CGContext,
          NSGraphicsContext.currentContext.isFlipped, (unsigned long)width, (unsigned long)height, scale);
#endif
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform scaleXBy:scale yBy:scale];
    [transform translateXBy:(NSMinX(textureRect) - (CGFloat)node.node.x) * -1.0
                       yBy:(NSMinY(textureRect) - (CGFloat)node.node.y) * -1.0];
    [transform concat];
    CJGuiInternalComposableSceneNode *localNode = [[CJGuiInternalComposableSceneNode alloc] init];
    CjguiInternalRendererComposableNode localValue = node.node;
    localValue.x = 0; localValue.y = 0;
    localValue.clipX -= node.node.x; localValue.clipY -= node.node.y;
    if (localValue.clipConstraintCount > 0 &&
        localValue.clipConstraintCount <= CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY) {
        localValue.clip0X -= node.node.x; localValue.clip0Y -= node.node.y;
        localValue.clip1X -= node.node.x; localValue.clip1Y -= node.node.y;
        localValue.clip2X -= node.node.x; localValue.clip2Y -= node.node.y;
        localValue.clip3X -= node.node.x; localValue.clip3Y -= node.node.y;
    }
    // Ancestor clips still apply in accepted visual space at encode. A tile
    // prepares only its own node-local pixels, independent of those clips or
    // later translation. Passing the full natural node height here asked
    // TextKit to lay out and draw every offscreen glyph for every tile.
    NSRect localPaintRect = NSIntersectionRect(
        NSOffsetRect(textureRect, -(CGFloat)node.node.x, -(CGFloat)node.node.y),
        NSMakeRect(0, 0, (CGFloat)localValue.width, (CGFloat)localValue.height));
    localValue.clipX = NSMinX(localPaintRect); localValue.clipY = NSMinY(localPaintRect);
    localValue.clipWidth = NSWidth(localPaintRect); localValue.clipHeight = NSHeight(localPaintRect);
    localValue.clipConstraintCount = 1;
    localValue.clip0X = localValue.clipX; localValue.clip0Y = localValue.clipY;
    localValue.clip0Width = localValue.clipWidth; localValue.clip0Height = localValue.clipHeight;
    localValue.clip0CornerRadius = 0.0;
    localNode.node = localValue; localNode.label = node.label; localNode.value = node.value;
    // This calls the same active TextKit graph/cache used for input, scroll,
    // selection and candidate geometry.  No second editable body or layout
    // owner is created for the Metal projection.
    uint64_t contextPrepareMicros = CjguiMonotonicMicros() - rasterStarted - allocationMicros;
    uint64_t drawMethodStarted = CjguiMonotonicMicros();
    uint64_t layoutMicros = 0, drawMicros = 0, saveMicros = 0, clipMicros = 0, restoreMicros = 0;
    NSUInteger drawnGlyphs = 0;
    [self drawMultilineNode:localNode active:active sourceLayout:sourceLayout outLayoutMicros:&layoutMicros
            outDrawMicros:&drawMicros outSaveMicros:&saveMicros outClipMicros:&clipMicros
            outRestoreMicros:&restoreMicros outGlyphs:&drawnGlyphs];
    uint64_t drawMethodMicros = CjguiMonotonicMicros() - drawMethodStarted;
    uint64_t contextRestoreStarted = CjguiMonotonicMicros();
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext setCurrentContext:previousContext];
    uint64_t contextRestoreMicros = CjguiMonotonicMicros() - contextRestoreStarted;
    uint8_t *pixels = bgra.mutableBytes;
    uint64_t normalizeStarted = CjguiMonotonicMicros();
#ifdef CJGUI_INTERNAL_TESTING
    NSUInteger firstX = width, firstY = height, lastX = 0, lastY = 0;
    BOOL hasPixels = NO;
#endif
    CjguiNormalizeTextBitmapBGRA(pixels, width, height, bytesPerRow);
    uint64_t normalizeMicros = CjguiMonotonicMicros() - normalizeStarted;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t alphaScanStarted = CjguiMonotonicMicros();
    if (CjguiTestVerboseGlyphDiagnosticsEnabled() || CjguiTestTileCostDiagnosticsEnabled()) {
        for (NSUInteger y = 0; y < height; y++) {
            uint8_t *row = pixels + y * bytesPerRow;
            for (NSUInteger x = 0; x < width; x++) {
                if (row[x * 4 + 3] == 0) continue;
                hasPixels = YES; firstX = MIN(firstX, x); firstY = MIN(firstY, y);
                lastX = MAX(lastX, x); lastY = MAX(lastY, y);
            }
        }
    }
    uint64_t alphaScanMicros = CjguiMonotonicMicros() - alphaScanStarted;
    if (active && CjguiTestVerboseGlyphDiagnosticsEnabled()) NSLog(@"cjgui: multiline raster bitmap node=%llu hasPixels=%d bounds=%lu,%lu-%lu,%lu size=%lux%lu",
                      node.node.nodeId, hasPixels, (unsigned long)firstX, (unsigned long)firstY,
                      (unsigned long)lastX, (unsigned long)lastY, (unsigned long)width, (unsigned long)height);
#endif
    uint64_t bitmapReleaseStarted = CjguiMonotonicMicros();
    CGContextRelease(bitmap);
    uint64_t bitmapReleaseMicros = CjguiMonotonicMicros() - bitmapReleaseStarted;
    uint64_t textureCreateStarted = CjguiMonotonicMicros();
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                            width:width height:height mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [metalView.device newTextureWithDescriptor:descriptor];
    if (!texture) { CjguiDropTextCpuScratch(metalView, byteCount); return nil; }
    uint64_t textureCreateMicros = CjguiMonotonicMicros() - textureCreateStarted;
    uint64_t workloadUploadStarted = CjguiMonotonicMicros();
    uint64_t diagnosticUploadStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (diagnosticTiming) diagnosticSession.diagnosticRasterNanoseconds = CjguiSaturatingAddU64(
        diagnosticSession.diagnosticRasterNanoseconds, diagnosticUploadStarted - diagnosticRasterStarted);
    metalView.textRasterCount = CjguiSaturatingAddU64(metalView.textRasterCount, 1);
    metalView.textRasterBytes = CjguiSaturatingAddU64(metalView.textRasterBytes, byteCount);
    metalView.textRasterMicros = CjguiSaturatingAddU64(metalView.textRasterMicros,
                                                        workloadUploadStarted - rasterStarted);
 #ifdef CJGUI_INTERNAL_TESTING
    uint64_t uploadStarted = workloadUploadStarted;
    uint64_t recordStarted = uploadStarted;
    NSString *recordedText = active ? self.inputProxy.string : node.value;
    CjguiRecordTextWork(metalView, node.node.projectionVersion,
                        [recordedText lengthOfBytesUsingEncoding:NSUTF8StringEncoding], reason);
    uint64_t recordMicros = CjguiMonotonicMicros() - recordStarted;
    metalView.testComposableTextRasterCount = CjguiSaturatingAddU64(metalView.testComposableTextRasterCount, 1);
    metalView.testComposableTextRasterBytes = CjguiSaturatingAddU64(metalView.testComposableTextRasterBytes, byteCount);
    metalView.testComposableTextRasterMicros = CjguiSaturatingAddU64(metalView.testComposableTextRasterMicros,
                                                                       uploadStarted - rasterStarted);
#endif
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:bgra.bytes bytesPerRow:bytesPerRow];
    uint64_t diagnosticUploadEnded = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (diagnosticTiming) diagnosticSession.diagnosticUploadNanoseconds = CjguiSaturatingAddU64(
        diagnosticSession.diagnosticUploadNanoseconds, diagnosticUploadEnded - diagnosticUploadStarted);
    uint64_t workloadUploadEnded = CjguiMonotonicMicros();
    metalView.textUploadCount = CjguiSaturatingAddU64(metalView.textUploadCount, 1);
    metalView.textUploadBytes = CjguiSaturatingAddU64(metalView.textUploadBytes, byteCount);
    metalView.textUploadMicros = CjguiSaturatingAddU64(metalView.textUploadMicros,
                                                        workloadUploadEnded - workloadUploadStarted);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t uploadEnded = workloadUploadEnded;
    if (active && CjguiTestTileCostDiagnosticsEnabled()) {
        NSLog(@"CJGUI_ACTIVE_TILE_COST node=%llu rect=%@ pixels=%llu glyphs=%lu allocation_us=%llu context_prepare_us=%llu draw_method_us=%llu layout_us=%llu save_us=%llu clip_us=%llu draw_us=%llu restore_us=%llu context_restore_us=%llu normalize_us=%llu alpha_scan_us=%llu bitmap_release_us=%llu texture_create_us=%llu record_us=%llu upload_us=%llu total_us=%llu",
              (unsigned long long)node.node.nodeId, NSStringFromRect(textureRect),
              (unsigned long long)(width * height), (unsigned long)drawnGlyphs,
              (unsigned long long)allocationMicros, (unsigned long long)contextPrepareMicros,
              (unsigned long long)drawMethodMicros, (unsigned long long)layoutMicros,
              (unsigned long long)saveMicros, (unsigned long long)clipMicros,
              (unsigned long long)drawMicros, (unsigned long long)restoreMicros,
              (unsigned long long)contextRestoreMicros,
              (unsigned long long)normalizeMicros, (unsigned long long)alphaScanMicros,
              (unsigned long long)bitmapReleaseMicros, (unsigned long long)textureCreateMicros,
              (unsigned long long)recordMicros,
              (unsigned long long)(uploadEnded - uploadStarted),
              (unsigned long long)(uploadEnded - rasterStarted));
    }
    metalView.testComposableTextUploadCount = CjguiSaturatingAddU64(metalView.testComposableTextUploadCount, 1);
    metalView.testComposableTextUploadBytes = CjguiSaturatingAddU64(metalView.testComposableTextUploadBytes, byteCount);
    metalView.testComposableTextUploadMicros = CjguiSaturatingAddU64(metalView.testComposableTextUploadMicros,
                                                                       uploadEnded - uploadStarted);
#endif
    if (outByteCount) *outByteCount = byteCount;
    if (outTextureRect) *outTextureRect = textureRect;
    CjguiDropTextCpuScratch(metalView, byteCount);
    return texture;
}
- (NSString *)activeMultilineTileKeyForNode:(CJGuiInternalComposableSceneNode *)node scale:(CGFloat)scale {
    NSString *runsSignature = [self activeTextRunsSignatureForNode:node];
    return [NSString stringWithFormat:@"multiline_tile_v2:%llu:%llu:%llu:%lld:%@:%@:%0.3f:%0.3f:%lld:%lld:%@",
        (unsigned long long)self.activeTextBodyGeneration,
        (unsigned long long)self.activeTextAttributedGeneration,
        (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
        self.activeTextLayoutSignature ?: @"", runsSignature ?: @"",
        [self multilineScrollOffsetForNode:node], scale,
        (long long)node.node.width, (long long)node.node.height,
        CjguiComposableTextClipSignature(node)];
}

// A static accepted body texture may serve the first focused frame only when
// every raster input is still identical. This is recomputed from the retained
// layout, actual active attributed storage, tile geometry and current owner
// state; generation changes alone neither grant nor deny reuse.
- (BOOL)provesAcceptedStaticMultilineTilesForActiveNode:(CJGuiInternalComposableSceneNode *)node
                                               textureRect:(NSRect)textureRect
                                                     tiles:(NSArray<NSValue *> *)tiles
                                                     scale:(CGFloat)scale {
    if (!node) return NO;
    uint32_t rejected = 0;
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        self.activeNodeId != node.node.nodeId || self.activeProjectionVersion != node.node.projectionVersion ||
        self.activeNodeResourceId != node.node.resourceId || self.activeNodeKind != node.node.nodeKind ||
        self.activeTextTexturePreparationFailed || self.activeTextDirtyVisibleRectValid) rejected |= 1u;
    if (!isfinite(scale) || scale <= 0.0 || scale > 4.0 || tiles.count == 0) rejected |= 2u;
    if (!node.preparedTextLayout.storage || !node.preparedTextLayout.layoutManager ||
        !node.preparedTextLayout.container || !self.inputProxy.textStorage) rejected |= 4u;
    if (node.value.length == 0 || ![node.value isEqualToString:self.inputProxy.string ?: @""] ||
        ![node.styleRunsSignature isEqualToString:[self activeTextRunsSignatureForNode:node]] ||
        (node.preparedTextLayout.storage && self.inputProxy.textStorage &&
         !CjguiAttributedTextRasterAttributesEqual(node.preparedTextLayout.storage,
                                                    self.inputProxy.textStorage))) rejected |= 8u;

    NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
    NSRect expectedTextRect = NSInsetRect(bounds, 7.0, 6.0);
    NSTextContainer *staticContainer = node.preparedTextLayout.container;
    NSTextContainer *activeContainer = self.inputProxy.textContainer;
    CGFloat contentWidth = NSWidth(expectedTextRect);
    if (!staticContainer || NSIsEmptyRect(expectedTextRect) ||
        !NSEqualRects(node.preparedTextLayout.textRect, expectedTextRect) ||
        fabs(staticContainer.size.width - contentWidth) >= 0.001 ||
        staticContainer.size.height != CGFLOAT_MAX ||
        fabs(activeContainer.containerSize.width - contentWidth) >= 0.001 ||
        activeContainer.containerSize.height != CGFLOAT_MAX ||
        staticContainer.lineFragmentPadding != activeContainer.lineFragmentPadding ||
        staticContainer.lineBreakMode != activeContainer.lineBreakMode ||
        staticContainer.widthTracksTextView || activeContainer.widthTracksTextView ||
        activeContainer.maximumNumberOfLines != 0 ||
        ![self.activeTextLayoutSignature isEqualToString:
            [self activeTextLayoutSignatureForNode:node contentWidth:contentWidth]] ||
        ![self.activeTextAttributeSignature isEqualToString:[self activeTextAttributeSignatureForNode:node]] ||
        [self multilineScrollOffsetForNode:node] != 0.0 ||
        !NSEqualRects(textureRect, CjguiComposableTextTextureRectForNode(node))) rejected |= 16u;

    NSString *staticKey = CjguiComposableTextTextureKey(node, scale, scale, node.value, textureRect);
    NSRect tileUnion = tiles.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    NSPoint origin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    if (staticKey.length == 0 || ![node.textTextureCacheKey isEqualToString:staticKey] ||
        !CjguiComposableTextTilesAlreadyCovered(node, staticKey, tiles, scale) ||
        !NSEqualRects(node.textTextureRect, tileUnion) ||
        !NSEqualPoints(node.textTileLayoutOrigin, origin)) rejected |= 32u;
    if (rejected && getenv("CJGUI_TRACE_STATIC_TILE_PROOF")) {
        fprintf(stderr, "static_active_tile_proof rejected=%u full_attr_equal=%d value_equal=%d runs_equal=%d "
            "text_rect_equal=%d static_hmax=%d active_hmax=%d key_equal=%d scroll=%.3f tiles=%lu\n",
            rejected,
            node.preparedTextLayout.storage && self.inputProxy.textStorage &&
                CjguiAttributedTextRasterAttributesEqual(node.preparedTextLayout.storage,
                                                         self.inputProxy.textStorage),
            [node.value isEqualToString:self.inputProxy.string ?: @""],
            [node.styleRunsSignature isEqualToString:[self activeTextRunsSignatureForNode:node]],
            staticContainer && NSEqualRects(node.preparedTextLayout.textRect, expectedTextRect),
            staticContainer && staticContainer.size.height == CGFLOAT_MAX,
            activeContainer.containerSize.height == CGFLOAT_MAX,
            [node.textTextureCacheKey isEqualToString:staticKey],
            [self multilineScrollOffsetForNode:node], (unsigned long)tiles.count);
    }
    return rejected == 0;
}

- (void)refreshGpuTextForActiveInput {
    uint64_t ownerPhaseStarted = cjgui_internal_renderer_owner_trace_ns();
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t refreshStarted = CjguiMonotonicMicros();
#endif
    CJGuiInternalMetalView *metalView = self.session.view;
    if (self.sourceInputParked || self.detachedSourcePreparation) return;
    if (!metalView || self.activeNodeId == 0 || !CjguiComposableNodeIsTextInput(self.activeNodeKind)) {
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "refresh_gpu_text_for_active_input", ownerPhaseStarted);
        return;
    }
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion) {
            active = node;
            break;
        }
    }
    if (!active || active.node.clipWidth <= 0 || active.node.clipHeight <= 0) {
        CjguiTraceOwnerPhase(self.session.rendererSessionToken, "refresh_gpu_text_for_active_input", ownerPhaseStarted);
        return;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (self.session.testMidworkArmed &&
        active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        CJGuiInternalSession *source = self.session;
        source.testMidworkArmed = NO;
        uint64_t sourceToken = source.rendererSessionToken;
        uint64_t epoch = source.testMidworkEpoch;
        uint64_t targetToken = source.testMidworkTargetSession;
        uint32_t targetIndex = source.testMidworkTargetIndex;
        uint32_t eventKind = source.testMidworkEventKind;
        NSString *payload = [source.testMidworkText copy] ?: @"";
        uint32_t delayMicros = source.testMidworkDelayMicros;
        source.testMidworkAStartMicros = CjguiMonotonicMicros();
        source.testMidworkProducerReadyMicros = source.testMidworkAStartMicros;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delayMicros * NSEC_PER_USEC),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            uint64_t posted = CjguiMonotonicMicros();
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *liveSource = CjguiLookupSession(sourceToken);
                if (!liveSource || liveSource.testMidworkEpoch != epoch) return;
                liveSource.testMidworkProducerPostMicros = posted;
                CJGuiInternalSession *target = CjguiLookupSession(targetToken);
                liveSource.testMidworkEnqueueStatus = target &&
                    CjguiEnqueueComposableInteraction(target, eventKind, targetIndex,
                                                      payload, NSMakeRange(0, 0))
                    ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                liveSource.testMidworkNativeEnqueueMicros = CjguiMonotonicMicros();
            });
        });
    }
#endif
    NSString *activeValue = self.inputProxy.string ?: @"";
    CGFloat scale = [metalView currentBackingScale];
    scale = MAX(1.0, scale);
    if (active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        [self prepareActiveMultilineFallbackRunsForNode:active];
        NSArray<NSValue *> *previousSelectionRects = active.textSelectionRects;
        NSArray<NSValue *> *previousMarkedRects = active.textMarkedRects;
        NSRect previousCaretRect = active.textCaretRect;
        NSRect previousScrollbarRect = active.textScrollbarRect;
#ifdef CJGUI_INTERNAL_TESTING
        uint64_t decorationsStarted = CjguiMonotonicMicros();
#endif
        [self updateActiveMultilineTextDecorationsForNode:active];
        [self applyDeclaredInputCaretToNode:active];
#ifdef CJGUI_INTERNAL_TESTING
        self.testInputCallbackTrace.decorationsMicros += CjguiMonotonicMicros() - decorationsStarted;
        uint64_t keyStarted = CjguiMonotonicMicros();
#endif
        NSRect textureRect = CjguiComposableTextTextureRectForNode(active);
        // The key must cover every input that changes the derived pixels:
        // body generation (content), attributed generation (framework/runs/
        // composition attribute content), layout signature, the caller-owned
        // runs, scroll/scale/viewport and clip. The DYNAMIC text alpha is
        // deliberately absent — it is applied once at encode and must never
        // invalidate this cached texture.
        NSString *key = [self activeMultilineTileKeyForNode:active scale:scale];
#ifdef CJGUI_INTERNAL_TESTING
        self.testInputCallbackTrace.keyConstructionMicros += CjguiMonotonicMicros() - keyStarted;
#endif
        BOOL forceFullBodyPreparation = NO;
#ifdef CJGUI_INTERNAL_TESTING
        forceFullBodyPreparation = self.testForceFullBodyPreparationOnSelection;
#endif
        uint64_t plannedBytes = 0;
        NSArray<NSValue *> *tileRects = CjguiPlanComposableTextTiles(textureRect,
            CjguiComposableTextNodeLayoutRect(active), scale, &plannedBytes);
        CGFloat sourceScroll = [self multilineScrollOffsetForNode:active];
        CjguiTextRasterSourceCredential *candidateSource = CjguiCreateTextRasterSourceCredential(
            active, self.inputProxy.textStorage, self.inputProxy.layoutManager, self.inputProxy.textContainer,
            self.inputProxy, activeValue, scale, textureRect, tileRects,
            NSMakePoint((CGFloat)active.node.x, (CGFloat)active.node.y), sourceScroll,
            self.activeTextBodyGeneration, self.activeTextAttributedGeneration);
        if (!CjguiTextRasterSourceCanSeal(candidateSource)) candidateSource = nil;
        BOOL sourceMatches = CjguiTextRasterSourceCredentialsEqual(
            active.textTextureSourceCredential, candidateSource);
        if (!sourceMatches || !CjguiComposableTextTilesAlreadyCovered(active, key, tileRects, scale) ||
            forceFullBodyPreparation || self.activeTextDirtyVisibleRectValid) {
            CjguiPreparedTextNodeLayout *rasterSourceLayout = candidateSource
                ? CjguiCreateSealedRasterLayout(candidateSource) : nil;
            BOOL usedSealedRaster = rasterSourceLayout != nil;
            if (candidateSource && !rasterSourceLayout) {
                candidateSource = nil;
                sourceMatches = NO;
            }
#ifdef CJGUI_INTERNAL_TESTING
            CjguiInternalTextWorkReason reason = self.testActiveTextWorkReason;
            self.testForceFullBodyPreparationOnSelection = NO;
            if ([self.activeTextTextureRetryKey isEqualToString:key] && self.activeTextTextureRetryCount > 0) {
                reason = CjguiInternalTextWorkReasonRetry;
            }
#endif
            if (![self.activeTextTextureRetryKey isEqualToString:key]) {
                self.activeTextTextureRetryKey = key;
                self.activeTextTextureRetryCount = 0;
                self.activeTextTexturePreparationFailed = NO;
            }
            uint64_t actualBytes = 0;
            NSMutableArray<id<MTLTexture>> *prepared = [NSMutableArray arrayWithCapacity:tileRects.count];
            NSString *oldKey = active.textTextureCacheKey ?: @"";
            NSRange oldPrefix = [oldKey rangeOfString:@":"];
            NSRange newPrefix = [key rangeOfString:@":"];
            NSRange oldSeparator = oldPrefix.location == NSNotFound ? NSMakeRange(NSNotFound, 0) :
                [oldKey rangeOfString:@":" options:0 range:NSMakeRange(NSMaxRange(oldPrefix),
                                                              oldKey.length - NSMaxRange(oldPrefix))];
            NSRange newSeparator = newPrefix.location == NSNotFound ? NSMakeRange(NSNotFound, 0) :
                [key rangeOfString:@":" options:0 range:NSMakeRange(NSMaxRange(newPrefix),
                                                           key.length - NSMaxRange(newPrefix))];
            BOOL mayReuseOtherTiles = !self.activeTextTexturePreparationFailed && !forceFullBodyPreparation &&
                sourceMatches &&
                ([oldKey isEqualToString:key] ||
                 (self.activeTextDirtyVisibleRectValid &&
                  oldSeparator.location != NSNotFound && newSeparator.location != NSNotFound &&
                  [[oldKey substringFromIndex:NSMaxRange(oldSeparator)]
                      isEqualToString:[key substringFromIndex:NSMaxRange(newSeparator)]]));
            uint64_t reusableBytes = 0;
            if (mayReuseOtherTiles) {
                for (NSValue *tile in tileRects) {
                    if (self.activeTextDirtyVisibleRectValid &&
                        NSIntersectsRect(self.activeTextDirtyVisibleRect, tile.rectValue)) continue;
                    id<MTLTexture> retained = CjguiComposableFindTextTileByLocalRect(
                        active, tile.rectValue, scale);
                    if (retained) reusableBytes += (uint64_t)retained.width * (uint64_t)retained.height * 4u;
                }
            }
            BOOL admitted = tileRects.count > 0 &&
                CjguiComposableTextTextureFitsSceneBudget(self.session, self.nodes, active, plannedBytes, reusableBytes);
#ifdef CJGUI_INTERNAL_TESTING
            if (self.session.forcedComposableTextPreparationFailures > 0) {
                self.session.forcedComposableTextPreparationFailures -= 1;
                admitted = NO;
            } else
#endif
            if (admitted) {
                for (NSUInteger tileIndex = 0; tileIndex < tileRects.count; tileIndex++) {
                    NSValue *rectValue = tileRects[tileIndex];
                    if (mayReuseOtherTiles &&
                        (!self.activeTextDirtyVisibleRectValid ||
                         !NSIntersectsRect(self.activeTextDirtyVisibleRect, rectValue.rectValue))) {
                        id<MTLTexture> retained = CjguiComposableFindTextTileByLocalRect(
                            active, rectValue.rectValue, scale);
                        if (retained) {
                            [prepared addObject:retained];
                            actualBytes += (uint64_t)retained.width * (uint64_t)retained.height * 4u;
                            continue;
                        }
                    }
                    @autoreleasepool {
                        uint64_t tileBytes = 0;
                        id<MTLTexture> texture = [self rasterizeMultilineNode:active active:YES
                                          sourceLayout:rasterSourceLayout scale:scale
                                          tileRect:rectValue.rectValue
                                          outByteCount:&tileBytes outTextureRect:NULL
#ifdef CJGUI_INTERNAL_TESTING
                                          reason:reason
#endif
                                          ];
                        if (!texture || tileBytes == 0) { admitted = NO; break; }
                        [prepared addObject:texture];
                        actualBytes += tileBytes;
                    }
                }
            }
            CjguiTextRasterSourceCredential *completedSource = CjguiCreateTextRasterSourceCredential(
                active, self.inputProxy.textStorage, self.inputProxy.layoutManager, self.inputProxy.textContainer,
                self.inputProxy, activeValue, scale, textureRect, tileRects,
                NSMakePoint((CGFloat)active.node.x, (CGFloat)active.node.y), sourceScroll,
                self.activeTextBodyGeneration, self.activeTextAttributedGeneration);
            BOOL sourceStableThroughRaster = !candidateSource ||
                CjguiTextRasterSourceCredentialsEqual(candidateSource, completedSource);
            if (admitted && prepared.count == tileRects.count && actualBytes == plannedBytes &&
                sourceStableThroughRaster) {
                uint64_t occupied = plannedBytes - reusableBytes;
                for (CJGuiInternalComposableSceneNode *held in self.nodes)
                    occupied += held.textTextureByteCount;
                self.session.composableTextCandidatePeakBytes = MAX(
                    self.session.composableTextCandidatePeakBytes, occupied);
                active.textTexture = prepared.count == 1 ? prepared.firstObject : nil;
                active.textTileTextures = prepared.count > 1 ? [prepared copy] : nil;
                active.textTileRects = prepared.count > 1 ? tileRects : nil;
                active.textTextureByteCount = actualBytes; active.textTextureCacheKey = key;
                active.textTextureSourceCredential = usedSealedRaster ? completedSource : nil;
                active.textVisibilityRasterLayout = (CjguiKeepMultilineSourcePaintLayout(self.session, active) ||
                    CjguiObserveAllTextSurfaceFrames()) ? rasterSourceLayout : nil;
                active.textTextureRect = prepared.count == 1 ? tileRects.firstObject.rectValue :
                    CjguiComposableTextTileUnion(tileRects);
                active.textTileLayoutOrigin = NSMakePoint((CGFloat)active.node.x, (CGFloat)active.node.y);
                self.activeTextDirtyVisibleRectValid = NO;
                self.activeTextTextureRetryKey = nil;
                self.activeTextTextureRetryCount = 0;
                self.activeTextTexturePreparationFailed = NO;
#ifdef CJGUI_INTERNAL_TESTING
                self.testActiveTextWorkReason = CjguiInternalTextWorkReasonUnknown;
#endif
            } else {
                // Do not discard the accepted projection while a derived
                // active texture allocation fails. One deferred retry handles
                // transient pressure even when the user types nothing else;
                // a repeated failure remains explicit and bounded.
                // Decorations belong to the same accepted content snapshot:
                // do not let a new caret/selection geometry overlay an old
                // retained body while this candidate is still rejected.
                active.textSelectionRects = previousSelectionRects;
                active.textMarkedRects = previousMarkedRects;
                active.textCaretRect = previousCaretRect;
                active.textScrollbarRect = previousScrollbarRect;
                self.activeTextTexturePreparationFailed = YES;
                if (self.activeTextTextureRetryCount < 1) {
                    self.activeTextTextureRetryCount += 1;
                    [self scheduleActiveTextResourcePreparation];
                }
            }
        } else if (tileRects.count > 0) {
            // A pure layout move changes draw destinations, not the retained
            // node-local body pixels. Keep their exact accepted grid cells.
            active.textTileRects = tileRects.count > 1 ? tileRects : nil;
            active.textTextureRect = tileRects.count == 1 ? tileRects.firstObject.rectValue :
                CjguiComposableTextTileUnion(tileRects);
            active.textTileLayoutOrigin = NSMakePoint((CGFloat)active.node.x, (CGFloat)active.node.y);
        }
        CjguiScheduleAcceptedTextPaintWake(self.session);
        [metalView setNeedsDisplay:YES];
#ifdef CJGUI_INTERNAL_TESTING
        if (self.session.testMidworkAStartMicros > 0 && self.session.testMidworkAEndMicros == 0)
            self.session.testMidworkAEndMicros = CjguiMonotonicMicros();
        self.testInputCallbackTrace.refreshMicros += CjguiMonotonicMicros() - refreshStarted;
#endif
        return;
    }
    NSString *displayText = CjguiComposableGpuTextValueWithActiveValue(active, activeValue);
    NSUInteger prefixLength = active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || active.label.length == 0
        ? 0 : active.label.length + 1;
    NSRange selected = CjguiComposedSelection(activeValue, self.inputProxy.selectedRange.location,
                                              NSMaxRange(self.inputProxy.selectedRange));
    selected.location = MIN(displayText.length, prefixLength + selected.location);
    selected.length = MIN(selected.length, displayText.length - selected.location);
    NSRange marked = self.inputProxy.markedRange;
    if (marked.location != NSNotFound) {
        marked.location = MIN(displayText.length, prefixLength + marked.location);
        marked.length = MIN(marked.length, displayText.length - marked.location);
    }
    BOOL drawsCaret = selected.length == 0 && CjguiInputProxyIsFirstResponder(self);
    NSArray<NSValue *> *previousSelectionRects = active.textSelectionRects;
    NSArray<NSValue *> *previousMarkedRects = active.textMarkedRects;
    NSRect previousCaretRect = active.textCaretRect;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t decorationsStarted = CjguiMonotonicMicros();
#endif
    [self updateActiveSingleLineTextDecorationsForNode:active displayText:displayText selection:selected
                                            markedRange:marked drawsCaret:drawsCaret];
    [self applyDeclaredInputCaretToNode:active];
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.decorationsMicros += CjguiMonotonicMicros() - decorationsStarted;
    uint64_t keyStarted = CjguiMonotonicMicros();
#endif
    NSRect textureRect = CjguiComposableTextTextureRectForNodeWithText(active, displayText);
    NSString *key = CjguiComposableTextTextureKey(active, scale, scale, displayText, textureRect);
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(textureRect,
        CjguiComposableTextNodeLayoutRect(active), scale, &plannedBytes);
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.keyConstructionMicros += CjguiMonotonicMicros() - keyStarted;
#endif
    if (!CjguiComposableTextTilesAlreadyCovered(active, key, tiles, scale)) {
#ifdef CJGUI_INTERNAL_TESTING
        CjguiInternalTextWorkReason reason = self.testActiveTextWorkReason;
        if ([self.activeTextTextureRetryKey isEqualToString:key] && self.activeTextTextureRetryCount > 0) {
            reason = CjguiInternalTextWorkReasonRetry;
        }
#endif
        if (![self.activeTextTextureRetryKey isEqualToString:key]) {
            self.activeTextTextureRetryKey = key;
            self.activeTextTextureRetryCount = 0;
            self.activeTextTexturePreparationFailed = NO;
        }
        id<MTLTexture> texture = nil;
        uint64_t freshBytes = tiles.count > 0
            ? CjguiComposableFreshTextTileBytes(active, key, tiles, scale) : UINT64_MAX;
        BOOL admitted = tiles.count > 0 && plannedBytes > 0 && freshBytes <= plannedBytes &&
            CjguiComposableTextTextureFitsSceneBudget(self.session, self.nodes, active,
                plannedBytes, plannedBytes - freshBytes);
#ifdef CJGUI_INTERNAL_TESTING
        if (admitted && self.session.forcedComposableTextPreparationFailures > 0) {
            self.session.forcedComposableTextPreparationFailures -= 1;
            admitted = NO;
        } else
#endif
        if (admitted) {
            texture = CjguiComposableTextTexture(metalView, active, scale, scale, displayText
#ifdef CJGUI_INTERNAL_TESTING
                                                        , reason
#endif
                                                        );
        }
        if (texture && CjguiComposableTextTilesAlreadyCovered(active, key, tiles, scale)) {
            self.activeTextTextureRetryKey = nil;
            self.activeTextTextureRetryCount = 0;
            self.activeTextTexturePreparationFailed = NO;
#ifdef CJGUI_INTERNAL_TESTING
            self.testActiveTextWorkReason = CjguiInternalTextWorkReasonUnknown;
#endif
        } else {
            // Focused single-line fields share the same accepted-scene budget
            // and bounded recovery contract as focused multiline fields.  The
            // old texture remains installed until an admitted replacement is
            // ready, so an allocation failure cannot blank live input.
            active.textSelectionRects = previousSelectionRects;
            active.textMarkedRects = previousMarkedRects;
            active.textCaretRect = previousCaretRect;
            self.activeTextTexturePreparationFailed = YES;
            if (self.activeTextTextureRetryCount < 1) {
                self.activeTextTextureRetryCount += 1;
                [self scheduleActiveTextResourcePreparation];
            }
        }
    }
    else if (tiles.count > 0) {
        CjguiAdoptComposableTextTilePlacement(active,tiles);
    }
    CjguiTraceSingleLinePlacement(self.session,active,2);
    // An accepted scene may already have been submitted before the retained
    // text field's selection was painted. A range has no caret blink to
    // publish it later. Present the real proxy geometry when it changes.
    if (active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        CjguiInputProxyIsFirstResponder(self) && !self.activeTextTexturePreparationFailed &&
        ![previousSelectionRects isEqualToArray:active.textSelectionRects ?: @[]]) {
        [self scheduleAcceptedScenePresent];
    }
    // The TextKit object remains only the first-responder/IME authority. Its
    // glyph body is the derived texture while its transient decorations are
    // regular Metal geometry, and later scene nodes retain painter order.
    [metalView setNeedsDisplay:YES];
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.refreshMicros += CjguiMonotonicMicros() - refreshStarted;
#endif
    CjguiTraceOwnerPhase(self.session.rendererSessionToken, "refresh_gpu_text_for_active_input", ownerPhaseStarted);
}
- (void)markActiveTextFallbackRunsDirtyForRange:(NSRange)range {
    self.activeTextFallbackRunsDirty = YES;
    if (self.activeTextFallbackNeedsFullRefresh || range.location == NSNotFound) return;
    if (!self.activeTextFallbackHasDirtyRange) {
        self.activeTextFallbackDirtyRange = range;
        self.activeTextFallbackHasDirtyRange = YES;
        return;
    }
    NSUInteger start = MIN(self.activeTextFallbackDirtyRange.location, range.location);
    NSUInteger leftEnd = NSMaxRange(self.activeTextFallbackDirtyRange);
    NSUInteger rightEnd = NSMaxRange(range);
    if (leftEnd < self.activeTextFallbackDirtyRange.location || rightEnd < range.location) {
        self.activeTextFallbackNeedsFullRefresh = YES;
        self.activeTextFallbackHasDirtyRange = NO;
        return;
    }
    self.activeTextFallbackDirtyRange = NSMakeRange(start, MAX(leftEnd, rightEnd) - start);
}
- (void)markActiveTextFallbackRunsDirtyForWholeValue {
    self.activeTextFallbackRunsDirty = YES;
    self.activeTextFallbackNeedsFullRefresh = YES;
    self.activeTextFallbackHasDirtyRange = NO;
}
- (void)remapActiveTextFallbackDirtyRangeForEditRange:(NSRange)range replacementLength:(NSUInteger)replacementLength {
    if (!self.activeTextFallbackHasDirtyRange || self.activeTextFallbackNeedsFullRefresh ||
        range.location == NSNotFound || range.location > NSUIntegerMax - range.length) return;
    NSRange prior = self.activeTextFallbackDirtyRange;
    if (prior.location == NSNotFound || prior.location > NSUIntegerMax - prior.length) {
        [self markActiveTextFallbackRunsDirtyForWholeValue];
        return;
    }
    NSUInteger editStart = range.location, editEnd = NSMaxRange(range);
    NSUInteger priorStart = prior.location, priorEnd = NSMaxRange(prior);
    if (priorEnd <= editStart) return;
    if (replacementLength > NSUIntegerMax - editStart) {
        [self markActiveTextFallbackRunsDirtyForWholeValue];
        return;
    }
    NSUInteger replacementEnd = editStart + replacementLength;
    NSInteger delta = replacementLength >= range.length
        ? (NSInteger)MIN((NSUInteger)NSIntegerMax, replacementLength - range.length)
        : -(NSInteger)MIN((NSUInteger)NSIntegerMax, range.length - replacementLength);
    NSUInteger mappedStart = priorStart, mappedEnd = priorEnd;
    if (priorStart >= editEnd) {
        if ((delta >= 0 && priorStart > NSUIntegerMax - (NSUInteger)delta) ||
            (delta < 0 && priorStart < (NSUInteger)(-delta)) ||
            (delta >= 0 && priorEnd > NSUIntegerMax - (NSUInteger)delta) ||
            (delta < 0 && priorEnd < (NSUInteger)(-delta))) {
            [self markActiveTextFallbackRunsDirtyForWholeValue];
            return;
        }
        mappedStart = delta >= 0 ? priorStart + (NSUInteger)delta : priorStart - (NSUInteger)(-delta);
        mappedEnd = delta >= 0 ? priorEnd + (NSUInteger)delta : priorEnd - (NSUInteger)(-delta);
    } else {
        // An edit intersects a previously dirty run. Its surviving suffix is
        // shifted into the new document; include both it and replacement.
        mappedStart = MIN(priorStart, editStart);
        if (priorEnd > editEnd) {
            if ((delta >= 0 && priorEnd > NSUIntegerMax - (NSUInteger)delta) ||
                (delta < 0 && priorEnd < (NSUInteger)(-delta))) {
                [self markActiveTextFallbackRunsDirtyForWholeValue];
                return;
            }
            mappedEnd = delta >= 0 ? priorEnd + (NSUInteger)delta : priorEnd - (NSUInteger)(-delta);
        } else {
            mappedEnd = replacementEnd;
        }
        mappedEnd = MAX(mappedEnd, replacementEnd);
    }
    self.activeTextFallbackDirtyRange = NSMakeRange(mappedStart, mappedEnd - mappedStart);
}
- (NSRange)fallbackAffectedRangeAfterEditAt:(NSUInteger)location replacementLength:(NSUInteger)replacementLength
                                      value:(NSString *)value {
    NSUInteger length = value.length;
    if (length == 0) return NSMakeRange(0, 0);
    NSUInteger start = MIN(location, length);
    NSUInteger end = replacementLength > NSUIntegerMax - start ? length : MIN(length, start + replacementLength);
    // Include one adjacent composed sequence on each side: deleting a ZWJ,
    // variation selector or combining mark can join what used to be two runs.
    if (start > 0) start = [value rangeOfComposedCharacterSequenceAtIndex:start - 1].location;
    if (start < length) start = [value rangeOfComposedCharacterSequenceAtIndex:start].location;
    if (end > 0) end = NSMaxRange([value rangeOfComposedCharacterSequenceAtIndex:end - 1]);
    if (end < length) end = NSMaxRange([value rangeOfComposedCharacterSequenceAtIndex:end]);
    return NSMakeRange(start, end - start);
}
- (void)applySystemFallbackRunsToActiveInput {
    if (self.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT || !self.activeTextBaseFont ||
        self.inputProxy.hasMarkedText) return;
    NSTextStorage *storage = self.inputProxy.textStorage;
    NSString *value = storage.string ?: @"";
    if (value.length == 0) {
        self.activeTextFallbackRunsDirty = NO;
        self.activeTextFallbackNeedsFullRefresh = NO;
        self.activeTextFallbackHasDirtyRange = NO;
        return;
    }
    NSFont *baseFont = self.activeTextBaseFont;
    NSRange requested = self.activeTextFallbackNeedsFullRefresh ? NSMakeRange(0, value.length) :
        (self.activeTextFallbackHasDirtyRange ? self.activeTextFallbackDirtyRange : NSMakeRange(NSNotFound, 0));
    if (requested.location == NSNotFound) {
        self.activeTextFallbackRunsDirty = NO;
        self.activeTextFallbackNeedsFullRefresh = NO;
        self.activeTextFallbackHasDirtyRange = NO;
        return;
    }
    NSUInteger requestedStart = MIN(requested.location, value.length);
    NSUInteger requestedEnd = requested.length > NSUIntegerMax - requestedStart ? value.length :
        MIN(value.length, requestedStart + requested.length);
    // A zero-length deletion still changes the new left/right boundary. The
    // caller normally expands it, but retain a one-cluster fail-safe here.
    if (requestedStart == requestedEnd) {
        if (requestedStart > 0) requestedStart = [value rangeOfComposedCharacterSequenceAtIndex:requestedStart - 1].location;
        if (requestedEnd < value.length) requestedEnd = NSMaxRange([value rangeOfComposedCharacterSequenceAtIndex:requestedEnd]);
    }
    if (requestedStart >= value.length || requestedEnd <= requestedStart) {
        self.activeTextFallbackRunsDirty = NO;
        self.activeTextFallbackNeedsFullRefresh = NO;
        self.activeTextFallbackHasDirtyRange = NO;
        return;
    }
    requested.location = [value rangeOfComposedCharacterSequenceAtIndex:requestedStart].location;
    if (requestedEnd > 0) requestedEnd = NSMaxRange([value rangeOfComposedCharacterSequenceAtIndex:requestedEnd - 1]);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t fallbackStarted = CjguiMonotonicMicros();
#endif
    BOOL wasApplyingProjection = self.applyingProjection;
    self.applyingProjection = YES;
    [storage beginEditing];
    // Resolved-font cache keyed by the COMPLETE composed sequence string,
    // scoped to this single resolution pass (so a changed font environment or
    // content generation can never hit a stale entry). `CTFontCreateForString`
    // is deterministic for the same base font and same complete range content,
    // and Core Text fallback selection is NOT block/script-based: a cache key
    // may never be a partial sequence or a Unicode block. Large bodies are
    // dominated by a small set of distinct sequences, so this collapses the
    // dominant per-character Core Text calls without changing which font any
    // character resolves to.
    NSMutableDictionary<NSString *, NSFont *> *resolvedCache = [NSMutableDictionary dictionary];
    // First pass: resolve each composed sequence's font (cached), and merge
    // adjacent sequences that resolved to the same font into one run. The
    // input proxy carries a single attribute environment (font is the only
    // field this pass changes), so per-run attributes equal the per-sequence
    // attributes the previous per-sequence writes produced.
    NSMutableArray<NSValue *> *runRanges = [NSMutableArray array];
    NSMutableArray<NSFont *> *runFonts = [NSMutableArray array];
    NSRange pendingRun = NSMakeRange(NSNotFound, 0);
    NSFont *pendingFont = nil;
    for (NSUInteger location = requested.location; location < requestedEnd;) {
        NSRange range = [value rangeOfComposedCharacterSequenceAtIndex:location];
        NSString *sequenceKey = [value substringWithRange:range];
        NSFont *resolvedFont = resolvedCache[sequenceKey];
        if (!resolvedFont) {
            CTFontRef resolved = CTFontCreateForString((__bridge CTFontRef)baseFont,
                                                       (__bridge CFStringRef)value,
                                                       CFRangeMake(range.location, range.length));
            if (resolved) {
                resolvedFont = (__bridge_transfer NSFont *)resolved;
                resolvedCache[sequenceKey] = resolvedFont;
            }
        }
        // Two nil resolutions merge like two equal fonts: the previous
        // implementation skipped unresolved sequences entirely, so a nil run
        // is flushed without any attribute write.
        BOOL sameAsPending = (resolvedFont == nil && pendingFont == nil) ||
            (resolvedFont && pendingFont && [resolvedFont isEqual:pendingFont]);
        if (pendingRun.location == NSNotFound) {
            pendingRun = range;
            pendingFont = resolvedFont;
        } else if (sameAsPending) {
            pendingRun.length = NSMaxRange(range) - pendingRun.location;
        } else {
            [runRanges addObject:[NSValue valueWithRange:pendingRun]];
            [runFonts addObject:pendingFont]; // may be nil: skipped on write
            pendingRun = range;
            pendingFont = resolvedFont;
        }
        location = NSMaxRange(range);
    }
    if (pendingRun.location != NSNotFound) {
        [runRanges addObject:[NSValue valueWithRange:pendingRun]];
        [runFonts addObject:pendingFont];
    }
    // Second pass: only the resolved font belongs to fallback. Copying the
    // first character's entire attribute dictionary across a merged font run
    // would duplicate or erase style-run backgrounds, obliqueness and platform
    // composition attributes at every boundary within that run.
    for (NSUInteger index = 0; index < runRanges.count; index++) {
        NSFont *runFont = runFonts[index];
        if (!runFont) continue;
        NSRange run = runRanges[index].rangeValue;
        [storage addAttribute:NSFontAttributeName value:runFont range:run];
    }
    [storage endEditing];
    self.applyingProjection = wasApplyingProjection;
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.fallbackApplyCount += 1;
    self.testInputCallbackTrace.fallbackCharacters += requestedEnd - requested.location;
    self.testInputCallbackTrace.fallbackMicros += CjguiMonotonicMicros() - fallbackStarted;
#endif
    self.activeTextFallbackRunsDirty = NO;
    self.activeTextFallbackNeedsFullRefresh = NO;
    self.activeTextFallbackHasDirtyRange = NO;
}
// The runs signature the caller published for this node. The session table is
// authoritative (the setter stamps it onto reachable nodes), with the node's
// own stamped field as the fallback for a scene that predates the setter.
- (NSString *)activeTextRunsSignatureForNode:(CJGuiInternalComposableSceneNode *)node {
    if (self.detachedSourcePreparation)
        return self.detachedSourceRuns[@(node.node.nodeId)] ?: @"";
    // A prepared/accepted node owns its exact declaration. The session table
    // may already transport a successor B and cannot restyle live A.
    return node.styleRunsSignature ?: self.session.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
}

// These private attributes follow a run through TextKit edits. They identify
// precisely which optional decoration was installed by the framework, and
// remember any platform attribute that it temporarily covered. A new scene
// can retire an old run without clearing IME/other TextKit attributes.
static NSString *const CjguiActiveRunBackgroundOwner = @"cjgui.activeRun.backgroundOwner";
static NSString *const CjguiActiveRunObliqueOwner = @"cjgui.activeRun.obliqueOwner";

static void CjguiClearActiveRunAttribute(NSTextStorage *storage, NSString *key,
                                         NSString *ownerKey, NSRange all) {
    NSUInteger cursor = all.location;
    while (cursor < NSMaxRange(all)) {
        NSRange ownedRange = NSMakeRange(0, 0);
        NSDictionary *owner = [storage attribute:ownerKey atIndex:cursor effectiveRange:&ownedRange];
        ownedRange = NSIntersectionRange(ownedRange, all);
        if (ownedRange.length == 0) break;
        if (owner) {
            NSUInteger inner = ownedRange.location;
            while (inner < NSMaxRange(ownedRange)) {
                NSRange currentRange = NSMakeRange(0, 0);
                id current = [storage attribute:key atIndex:inner effectiveRange:&currentRange];
                NSRange slice = NSIntersectionRange(currentRange, ownedRange);
                if (slice.length == 0) break;
                // If the platform changed the decoration after our write,
                // keep that value. Only the exact framework value is retired.
                if (current && [current isEqual:owner[@"applied"]]) {
                    id previous = owner[@"previous"];
                    if (previous == [NSNull null]) {
                        [storage removeAttribute:key range:slice];
                    } else if (previous) {
                        [storage addAttribute:key value:previous range:slice];
                    }
                }
                inner = NSMaxRange(slice);
            }
            [storage removeAttribute:ownerKey range:ownedRange];
        }
        cursor = NSMaxRange(ownedRange);
    }
}

static void CjguiApplyActiveRunAttribute(NSTextStorage *storage, NSString *key,
                                         NSString *ownerKey, id value, NSRange range) {
    NSUInteger cursor = range.location;
    while (cursor < NSMaxRange(range)) {
        NSRange previousRange = NSMakeRange(0, 0);
        id previous = [storage attribute:key atIndex:cursor effectiveRange:&previousRange];
        NSRange slice = NSIntersectionRange(previousRange, range);
        if (slice.length == 0) break;
        NSDictionary *owner = @{ @"applied": value, @"previous": previous ?: [NSNull null] };
        [storage addAttributes:@{ key: value, ownerKey: owner } range:slice];
        cursor = NSMaxRange(slice);
    }
}

// Apply base and style-run attributes without replacing TextKit's whole
// attribute dictionaries. Base font/foreground/paragraph are framework-owned.
// Optional background/oblique belong to individual runs and are retired
// before new runs are layered on; unrelated platform keys survive.
- (void)applyActiveComposableTextAttributesForNode:(CJGuiInternalComposableSceneNode *)node
                                    baseAttributes:(NSDictionary *)baseAttributes {
    NSTextStorage *storage = self.inputProxy.textStorage;
    NSString *value = storage.string ?: @"";
    if (value.length == 0) return;
    NSRange all = NSMakeRange(0, value.length);
    CjguiClearActiveRunAttribute(storage, NSBackgroundColorAttributeName,
                                 CjguiActiveRunBackgroundOwner, all);
    CjguiClearActiveRunAttribute(storage, NSObliquenessAttributeName,
                                 CjguiActiveRunObliqueOwner, all);
    NSArray<NSString *> *frameworkKeys = @[ NSFontAttributeName, NSForegroundColorAttributeName,
                                            NSParagraphStyleAttributeName, NSKernAttributeName ];
    for (NSString *key in frameworkKeys) {
        id attributeValue = baseAttributes[key];
        if (attributeValue) [storage addAttribute:key value:attributeValue range:all];
        else if ([key isEqualToString:NSKernAttributeName]) [storage removeAttribute:key range:all];
    }
    NSString *encoded = [self activeTextRunsSignatureForNode:node];
    NSData *decoded = CjguiComposableDecodeStyleRuns(encoded);
    if (decoded.length == 0) return;
    const CjguiInternalTextStyleRun *runs = (const CjguiInternalTextStyleRun *)decoded.bytes;
    uint32_t runCount = (uint32_t)(decoded.length / sizeof(CjguiInternalTextStyleRun));
    NSAttributedString *attributed = CjguiComposableAttributedText(node, value, baseAttributes, runs, runCount);
    [attributed enumerateAttributesInRange:NSMakeRange(0, attributed.length)
                                   options:0
                                usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attrs,
                                             NSRange range, BOOL *stop) {
        (void)stop;
        NSMutableDictionary *runOwned = [NSMutableDictionary dictionary];
        for (NSString *key in frameworkKeys) {
            id attributeValue = attrs[key];
            if (attributeValue) runOwned[key] = attributeValue;
        }
        if (runOwned.count > 0) [storage addAttributes:runOwned range:range];
        id background = attrs[NSBackgroundColorAttributeName];
        if (background) CjguiApplyActiveRunAttribute(storage, NSBackgroundColorAttributeName,
            CjguiActiveRunBackgroundOwner, background, range);
        id oblique = attrs[NSObliquenessAttributeName];
        if (oblique) CjguiApplyActiveRunAttribute(storage, NSObliquenessAttributeName,
            CjguiActiveRunObliqueOwner, oblique, range);
    }];
}
- (void)prepareActiveMultilineFallbackRunsForNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node || node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t preparationStarted = CjguiMonotonicMicros();
#endif
    NSRect contentRect = NSInsetRect(CjguiComposableRect(node, self), 7.0, 6.0);
    // The TextKit storage is the glyph source for BOTH the focused multiline
    // texture and the layout used for selection/caret geometry. Its base
    // foreground is the style-owned OPAQUE colour: the dynamic node alpha is
    // applied exactly once at encode time and must never be baked into the
    // storage, otherwise the focused multiline texture would carry the
    // multiplier and be multiplied again when drawn. A style run's own alpha
    // (style runs) is style-owned and stays on its run.
    NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                              blue:node.node.textBlue alpha:1.0];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    // Preserve AppKit's default line-break strategy for the active multiline
    // proxy. Static multiline preparation uses the same strategy.
    NSFont *baseFont = CjguiComposableFont(node);
    NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: baseFont,
                                  NSForegroundColorAttributeName: textColor,
                                  NSParagraphStyleAttributeName: paragraph }, node);
    self.inputProxy.textContainer.maximumNumberOfLines = 0;
    self.inputProxy.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
    self.inputProxy.textContainer.containerSize = NSMakeSize(NSWidth(contentRect), CGFLOAT_MAX);
    self.inputProxy.textContainer.widthTracksTextView = NO;
    NSString *signature = [self activeTextLayoutSignatureForNode:node contentWidth:NSWidth(contentRect)];
    NSString *attributeSignature = [self activeTextAttributeSignatureForNode:node];
    NSString *runsSignature = [self activeTextRunsSignatureForNode:node];
    BOOL attributesChanged = ![attributeSignature isEqualToString:self.activeTextAttributeSignature];
    BOOL layoutChanged = ![signature isEqualToString:self.activeTextLayoutSignature];
    BOOL runsChanged = ![runsSignature isEqualToString:self.activeTextRunsSignature];
    // A composition (preedit) owns the storage while it is live; rewriting the
    // framework attributes then would clobber the input method's own
    // attributes. Defer the rewrite to the first non-composition prepare. The
    // composition event itself bumps the attributed generation, so the texture
    // still invalidates while composing.
    BOOL composing = self.inputProxy.hasMarkedText;
    BOOL storageAttributesChanged = (attributesChanged || runsChanged) && !composing;
    if (layoutChanged || attributesChanged) {
        self.applyingProjection = YES;
        if (storageAttributesChanged) {
            // Only the framework-owned keys and the caller-owned runs are
            // written; other run/composition attributes on the range survive.
            [self applyActiveComposableTextAttributesForNode:node baseAttributes:attributes];
            self.activeTextRunsSignature = runsSignature;
            self.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
            self.testInputCallbackTrace.wholeAttributeWriteCount += 1;
            self.testInputCallbackTrace.wholeAttributeCharacters += self.inputProxy.string.length;
#endif
        }
        self.inputProxy.typingAttributes = attributes;
        self.applyingProjection = NO;
        self.activeTextLayoutSignature = signature;
        // Keep the attribute signature unapplied while composing so the
        // deferred rewrite still fires once the composition ends.
        if (!composing) self.activeTextAttributeSignature = attributeSignature;
        self.activeTextBaseFont = baseFont;
        self.activeTextLayoutNeedsVisibleGlyphs = YES;
        self.activeTextHasExactContentHeight = NO;
        self.activeTextKnownContentHeight = 0.0;
        if (storageAttributesChanged) [self markActiveTextFallbackRunsDirtyForWholeValue];
    } else if (runsChanged && !composing) {
        // Only the caller-owned runs changed; no base layout input moved.
        self.applyingProjection = YES;
        [self applyActiveComposableTextAttributesForNode:node baseAttributes:attributes];
        self.activeTextRunsSignature = runsSignature;
        self.activeTextAttributedGeneration += 1;
        self.applyingProjection = NO;
        [self markActiveTextFallbackRunsDirtyForWholeValue];
    } else if (!self.activeTextBaseFont) {
        // A reused active identity can retain its layout signature across a
        // native focus hand-off; restore the value-owned base deterministically.
        self.activeTextBaseFont = baseFont;
    }
    if (self.activeTextFallbackRunsDirty && !self.inputProxy.hasMarkedText) {
        [self applySystemFallbackRunsToActiveInput];
        self.activeTextFallbackRunsDirty = NO;
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.preparationMicros += CjguiMonotonicMicros() - preparationStarted;
#endif
}
- (void)scheduleActiveTextResourcePreparation {
    if (self.sourceSelectionInstallActive || self.detachedSourcePreparation || self.sourceInputParked) return;
    if (self.activeTextResourcePreparationScheduled ||
        !CjguiComposableNodeIsTextInput(self.activeNodeKind)) return;
    self.activeTextResourcePreparationScheduled = YES;
    __weak CJGuiInternalComposableSceneOverlay *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        CJGuiInternalComposableSceneOverlay *overlay = weakSelf;
        if (!overlay) return;
        overlay.activeTextResourcePreparationScheduled = NO;
        [overlay refreshGpuTextForActiveInput];
        [overlay setNeedsDisplay:YES];
        if (!overlay.activeTextTexturePreparationFailed) [overlay scheduleAcceptedScenePresent];
    });
}
