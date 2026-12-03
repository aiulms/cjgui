// This older record proves the local input proxy only. In particular an
// offscreen proxy says nothing about cross-fragment declared backgrounds.
static void CjguiTraceSelectionDrawEncodedIfMatching(CJGuiInternalSession *ctx,
    CJGuiInternalMetalView *view, uint64_t frameIndex) {
    if (!ctx || !view || !CjguiOwnerPhaseTraceEnabled() || !ctx.selectionTraceTransferId ||
        ctx.selectionTraceDrawEncoded || ctx.sessionGeneration != ctx.selectionTraceSessionGeneration ||
        ctx.composableSceneVersion != ctx.selectionTraceSceneVersion ||
        ctx.ownedTextSessionBindingEpoch != ctx.selectionTraceBindingEpoch ||
        ctx.installedRangeProxyGeneration != ctx.selectionTraceProxyGeneration) return;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!overlay || !basis || overlay.installedRangeSelectionRevision != ctx.selectionTraceSelectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !overlay.inputProxy) return;
    NSRange actualSelection = overlay.inputProxy.selectedRange;
    if (actualSelection.location != ctx.selectionTraceStart16 ||
        NSMaxRange(actualSelection) != ctx.selectionTraceEnd16) return;

    CJGuiInternalComposableSceneNode *matched = nil;
    for (CJGuiInternalComposableSceneNode *candidate in view.composableNodes) {
        CjguiInternalRendererComposableNode raw = candidate.node;
        if (raw.nodeId == ctx.selectionTraceNodeId && raw.resourceId == ctx.selectionTraceResourceId &&
            raw.projectionVersion == ctx.selectionTraceProjectionVersion) {
            matched = candidate;
            break;
        }
    }
    if (!matched || matched.node.projectionVersion != ctx.composableSceneVersion) return;
    NSString *value = matched.value ?: @"";
    const char *valueUtf8 = value.UTF8String;
    NSUInteger valueLength = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (valueLength != basis.sourceUtf8.length ||
        (valueLength && (!valueUtf8 || memcmp(valueUtf8, basis.sourceUtf8.bytes, valueLength) != 0))) return;

    NSRect selectionBounds = NSZeroRect;
    NSArray<NSValue *> *selectionRects = CjguiEffectiveTransferTextSelectionRects(ctx, matched);
    for (NSValue *valueRect in selectionRects) {
        NSRect rect = valueRect.rectValue;
        if (NSIsEmptyRect(rect)) continue;
        selectionBounds = NSIsEmptyRect(selectionBounds) ? rect : NSUnionRect(selectionBounds, rect);
    }
    NSRect caret = CjguiEffectiveTransferTextCaretRect(ctx, matched);
    uint64_t transferId = ctx.selectionTraceTransferId;
    uint64_t ownerTurn = ctx.selectionTraceOwnerTurn;
    uint64_t sceneVersion = ctx.selectionTraceSceneVersion;
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_DRAW_ENCODED, frameIndex);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_FRAME_INDEX, frameIndex);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_DRAW_OWNER_TURN,
        CjguiOwnerTraceCurrentTurn());
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH, ctx.selectionTraceBindingEpoch);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_NODE_ID, ctx.selectionTraceNodeId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID, (uint64_t)ctx.selectionTraceResourceId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION, ctx.selectionTraceProjectionVersion);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION, ctx.selectionTraceProxyGeneration);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_REVISION, ctx.selectionTraceSelectionRevision);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_START16, ctx.selectionTraceStart16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_END16, ctx.selectionTraceEnd16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_COUNT, selectionRects.count);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_X_MILLI, CjguiSelectionTraceMilliPoints(NSMinX(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_Y_MILLI, CjguiSelectionTraceMilliPoints(NSMinY(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_WIDTH_MILLI, CjguiSelectionTraceMilliPoints(NSWidth(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_HEIGHT_MILLI, CjguiSelectionTraceMilliPoints(NSHeight(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_X_MILLI, CjguiSelectionTraceMilliPoints(NSMinX(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_Y_MILLI, CjguiSelectionTraceMilliPoints(NSMinY(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_WIDTH_MILLI, CjguiSelectionTraceMilliPoints(NSWidth(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_HEIGHT_MILLI, CjguiSelectionTraceMilliPoints(NSHeight(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_HIDDEN, matched.textCaretHidden ? 1u : 0u);
    ctx.selectionTraceDrawEncoded = YES;
}

typedef struct {
    BOOL available;
    BOOL empty;
    const char *reason;
    NSRect textRect;
    NSRect clip;
    NSUInteger utf8Start;
    NSUInteger utf8End;
} CjguiAcceptedTextVisibility;

static BOOL CjguiAcceptedTextVisibilityExtentMemoMatches(
    CJGuiInternalComposableSceneNode *node, NSString *body) {
    if (!node || !body || !node.textMeasureValid ||
        ![node.textMeasuredSource isEqualToString:body]) return NO;
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect drawRect = NSInsetRect(NSMakeRect(0.0, 0.0,
        MAX(0.0, (CGFloat)node.node.width), MAX(0.0, (CGFloat)node.node.height)),
        7.0, verticalInset);
    return node.textMeasuredWidth == NSWidth(drawRect) &&
        node.textMeasuredFontSize == node.node.fontSize &&
        node.textMeasuredLetterSpacing == node.node.letterSpacing &&
        node.textMeasuredLineHeight == node.node.lineHeightPoints &&
        node.textMeasuredFontWeight == node.node.fontWeight &&
        node.textMeasuredFontFamily == node.node.fontFamily &&
        node.textMeasuredNodeKind == node.node.nodeKind;
}

// Read only the already accepted TextKit graph. The no-additional-layout query
// is important here: diagnostics must never prepare glyphs or change the paint
// candidate whose visibility they describe.
static CjguiAcceptedTextVisibility CjguiAcceptedTextVisibilityForNode(
    CJGuiInternalComposableSceneNode *node, NSRect viewBounds) {
    CjguiAcceptedTextVisibility result = {0};
    result.reason = "missing_node";
    if (!node) return result;
    result.clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), viewBounds);
    result.reason = "missing_node_value";
    if (!node.value) return result;
    NSString *body = node.value;
    // An accepted candidate whose actual GPU coverage is empty needs no glyph
    // graph to prove visibility. Require its current intrinsic extent memo to
    // match the exact body and style first, so this geometry query can reuse
    // the existing memo without measuring or laying out anything.
    BOOL noPaintedResources = !node.textTexture && node.textTileTextures.count == 0 &&
        node.textTileRects.count == 0 && node.textTextureByteCount == 0;
    BOOL rawBoundsClipped = NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node), result.clip));
    if (noPaintedResources && (rawBoundsClipped ||
        (CjguiAcceptedTextVisibilityExtentMemoMatches(node, body) &&
         NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node, body))))) {
        NSRect currentLayoutBounds = NSOffsetRect(CjguiComposableTextNodeLayoutRect(node),
            (CGFloat)node.geometry.translateX, (CGFloat)node.geometry.translateY);
        CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        result.textRect = NSInsetRect(currentLayoutBounds, 7.0, verticalInset);
        if (!isfinite(NSMinX(result.textRect)) || !isfinite(NSMinY(result.textRect)) ||
            !isfinite(NSWidth(result.textRect)) || !isfinite(NSHeight(result.textRect)) ||
            !isfinite(NSMinX(result.clip)) || !isfinite(NSMinY(result.clip)) ||
            !isfinite(NSWidth(result.clip)) || !isfinite(NSHeight(result.clip))) {
            result.reason = "invalid_text_geometry";
            return result;
        }
        result.available = YES;
        result.empty = YES;
        result.reason = "empty_gpu_coverage";
        return result;
    }
    CjguiPreparedTextNodeLayout *prepared = node.textVisibilityRasterLayout ?: node.preparedTextLayout;
    result.reason = "missing_painted_layout";
    if ((node.textTexture || node.textTileTextures.count > 0) && !node.textVisibilityRasterLayout)
        return result;
    result.reason = "missing_prepared_layout";
    if (!prepared || !prepared.storage || !prepared.layoutManager || !prepared.container) return result;

    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    result.textRect = NSOffsetRect(prepared.textRect, NSMinX(nodeRect), NSMinY(nodeRect));
    result.reason = "prepared_body_mismatch";
    if (![prepared.storage.string isEqualToString:body]) return result;
    result.reason = "prepared_manager_storage_mismatch";
    if (prepared.layoutManager.textStorage != prepared.storage) return result;
    result.reason = "prepared_container_ownership_mismatch";
    if (![prepared.layoutManager.textContainers containsObject:prepared.container]) return result;

    // Empty accepted text has no glyph visibility to query, but its exact body
    // identity and prepared graph are still required.
    if (body.length == 0) {
        result.available = YES;
        result.empty = YES;
        result.reason = "none";
        return result;
    }
    result.reason = "layout_incomplete";
    NSUInteger firstUnlaid = prepared.layoutManager.firstUnlaidCharacterIndex;
    // A clipped multiline tile legitimately paints only a laid prefix. The
    // retained raster graph proves that paint; the editable lazy graph does
    // not. Query only glyphs already laid by that actual raster operation.
    if (firstUnlaid < body.length && !node.textVisibilityRasterLayout) return result;

    result.reason = "invalid_text_geometry";
    if (!isfinite(NSMinX(result.textRect)) || !isfinite(NSMinY(result.textRect)) ||
        !isfinite(NSWidth(result.textRect)) || !isfinite(NSHeight(result.textRect)) ||
        !isfinite(NSMinX(result.clip)) || !isfinite(NSMinY(result.clip)) ||
        !isfinite(NSWidth(result.clip)) || !isfinite(NSHeight(result.clip))) return result;

    result.available = YES;
    result.reason = "none";
    NSRect visible = NSIntersectionRect(result.textRect, result.clip);
    if (NSIsEmptyRect(visible)) {
        result.empty = YES;
        return result;
    }
    BOOL checkPaintedCoverage = node.textVisibilityRasterLayout &&
        (node.textTexture || node.textTileTextures.count > 0);
    NSRect paintedCoverage = NSZeroRect;
    if (checkPaintedCoverage) {
        paintedCoverage = NSOffsetRect(node.textTextureRect,
            NSMinX(nodeRect) - node.textTileLayoutOrigin.x,
            NSMinY(nodeRect) - node.textTileLayoutOrigin.y);
    }
    NSRect visibleLocal = NSOffsetRect(visible, -NSMinX(result.textRect), -NSMinY(result.textRect));
    if (!isfinite(prepared.sourceScroll) || prepared.sourceScroll < 0.0) {
        result.available = NO;
        result.reason = "invalid_raster_scroll";
        return result;
    }
    visibleLocal.origin.y += prepared.sourceScroll;
    NSLayoutManager *layout = prepared.layoutManager;
    NSUInteger glyphCount = firstUnlaid < body.length
        ? layout.firstUnlaidGlyphIndex : layout.numberOfGlyphs;
    NSRange glyphs = [layout glyphRangeForBoundingRectWithoutAdditionalLayout:visibleLocal
                                                              inTextContainer:prepared.container];
    if (glyphs.location == NSNotFound || glyphs.location > glyphCount ||
        glyphs.length > glyphCount - glyphs.location) {
        result.available = NO;
        result.reason = "invalid_glyph_range";
        return result;
    }
    if (glyphs.length == 0) {
        result.empty = YES;
        return result;
    }
    NSMutableArray<NSValue *> *visibleCharacterRanges = [NSMutableArray array];
    for (NSUInteger glyph = glyphs.location; glyph < NSMaxRange(glyphs); glyph++) {
        NSRange oneGlyph = NSMakeRange(glyph, 1);
        NSRect glyphBounds = [layout boundingRectForGlyphRange:oneGlyph inTextContainer:prepared.container];
        NSRect glyphIntersection = NSIntersectionRect(glyphBounds, visibleLocal);
        if (NSIsEmptyRect(glyphBounds) || NSIsEmptyRect(glyphIntersection)) continue;
        NSRange lineGlyphs = NSMakeRange(0, 0);
        NSRect lineBounds = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&lineGlyphs];
        NSRect lineIntersection = NSIntersectionRect(lineBounds, visibleLocal);
        if (lineGlyphs.location == NSNotFound || glyph < lineGlyphs.location ||
            glyph >= NSMaxRange(lineGlyphs) || NSIsEmptyRect(lineIntersection)) continue;
        // A short raster seals its actual ink, not the container's empty
        // horizontal padding. Require every already-laid visible glyph's
        // clipped bounds to belong to that real paint, without preparing more
        // layout or treating missing glyph coverage as an empty selection.
        NSRect visibleGlyphInView = NSOffsetRect(glyphIntersection,
            NSMinX(result.textRect), NSMinY(result.textRect) - prepared.sourceScroll);
        if (checkPaintedCoverage && !NSContainsRect(
                NSInsetRect(paintedCoverage, -0.001, -0.001), visibleGlyphInView)) {
            result.available = NO;
            result.reason = "paint_coverage_incomplete";
            return result;
        }
        NSRange characters = [layout characterRangeForGlyphRange:oneGlyph actualGlyphRange:NULL];
        if (characters.location == NSNotFound || characters.location > body.length ||
            characters.length == 0 || characters.length > body.length - characters.location) {
            result.available = NO;
            result.reason = "invalid_character_range";
            return result;
        }
        [visibleCharacterRanges addObject:[NSValue valueWithRange:characters]];
    }
    if (visibleCharacterRanges.count == 0) {
        result.empty = YES;
        return result;
    }
    [visibleCharacterRanges sortUsingComparator:^NSComparisonResult(NSValue *left, NSValue *right) {
        NSRange a = left.rangeValue, b = right.rangeValue;
        if (a.location < b.location) return NSOrderedAscending;
        if (a.location > b.location) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSRange characters = visibleCharacterRanges.firstObject.rangeValue;
    NSUInteger characterEnd = NSMaxRange(characters);
    for (NSUInteger index = 1; index < visibleCharacterRanges.count; index++) {
        NSRange next = visibleCharacterRanges[index].rangeValue;
        if (next.location > characterEnd) {
            result.available = NO;
            result.reason = "noncontiguous_visible_characters";
            return result;
        }
        characterEnd = MAX(characterEnd, NSMaxRange(next));
    }
    characters.length = characterEnd - characters.location;
    NSData *utf8 = [body dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSUInteger start = 0, end = 0;
    if (!utf8 || !CjguiAcceptedTextVisibilityUtf8Offset(body, characters.location, &start) ||
        !CjguiAcceptedTextVisibilityUtf8Offset(body, NSMaxRange(characters), &end) ||
        start > end || end > utf8.length) {
        result.available = NO;
        result.reason = "invalid_utf8_boundary";
        return result;
    }
    result.utf8Start = start;
    result.utf8End = end;
    result.empty = end == start;
    return result;
}

static void CjguiTraceAcceptedTextSurfaceEncoded(CJGuiInternalSession *ctx,
    CJGuiInternalMetalView *view, uint64_t frameIndex) {
    if (!ctx || !view || !CjguiOwnerFormattedProjectionEnabled()) return;
    BOOL continuous = CjguiObserveAllTextSurfaceFrames();
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    uint64_t revision = overlay.installedRangeSelectionRevision;
    if (ctx.surfaceTraceSceneVersion == ctx.composableSceneVersion &&
        ctx.surfaceTraceProxyGeneration == ctx.installedRangeProxyGeneration &&
        ctx.surfaceTraceSelectionRevision == revision && !continuous) return;
    ctx.surfaceTraceSceneVersion = ctx.composableSceneVersion;
    ctx.surfaceTraceProxyGeneration = ctx.installedRangeProxyGeneration;
    ctx.surfaceTraceSelectionRevision = revision;
    uint64_t now = cjgui_internal_renderer_owner_trace_ns();
    uint64_t transfer = ctx.installedRangeBasis.selectionTransferId;
    BOOL keyWindow = overlay.window.isKeyWindow;
    BOOL windowVisible = overlay.window.isVisible;
    BOOL windowMiniaturized = overlay.window.isMiniaturized;
    BOOL appActive = NSApp.isActive;
    BOOL proxyFirstResponder = overlay && CjguiInputProxyIsFirstResponder(overlay);
    NSUInteger visible = 0, declared = 0, proxyRects = 0, carets = 0;
    for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) continue;
        if (continuous) {
            CjguiAcceptedTextVisibility textVisibility =
                CjguiAcceptedTextVisibilityForNode(node, view.bounds);
            fprintf(stderr,"CJGUI_TEXT_SURFACE_TEXT_VISIBILITY mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu projection=%llu status=%s reason=%s text_rect=%.2f,%.2f,%.2f,%.2f clip=%.2f,%.2f,%.2f,%.2f visible_utf8_start=%lu visible_utf8_end=%lu result=%s\n",
                (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                (unsigned long long)node.node.projectionVersion,
                textVisibility.available ? "available" : "unavailable", textVisibility.reason,
                NSMinX(textVisibility.textRect),NSMinY(textVisibility.textRect),
                NSWidth(textVisibility.textRect),NSHeight(textVisibility.textRect),
                NSMinX(textVisibility.clip),NSMinY(textVisibility.clip),
                NSWidth(textVisibility.clip),NSHeight(textVisibility.clip),
                (unsigned long)textVisibility.utf8Start,(unsigned long)textVisibility.utf8End,
                textVisibility.available ? (textVisibility.empty ? "empty" : "range") : "unknown");
        }
        NSRect clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), view.bounds);
        BOOL nodeVisible=!NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node), clip));
        // The current installed focus can be just outside the clip during a
        // held edge drag. Trace its real, materialized raw layout as well;
        // do not count it as a visible node/caret or claim it was drawn.
        BOOL currentFocus=continuous && ctx.installedRangeBasis.hasReceipt &&
            node.node.nodeId==ctx.installedRangeBasis.candidate.nodeId &&
            node.node.resourceId==ctx.installedRangeBasis.candidate.resourceId &&
            node.node.nodeKind==ctx.installedRangeBasis.proxyNodeKind;
        if(!nodeVisible && !currentFocus)continue;
        if(nodeVisible)visible++;
        NSUInteger nodeDeclared = 0, nodeProxy = 0;
        for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
            NSRect rect = [decoration[@"rect"] rectValue];
            NSRect visibleRect = NSIntersectionRect(rect, clip);
            if (!NSIsEmptyRect(visibleRect)) {
                nodeDeclared++;
                if (continuous) fprintf(stderr,"CJGUI_TEXT_SURFACE_RECT mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu kind=declared rect=%.2f,%.2f,%.2f,%.2f\n",
                    (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                    (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                    (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                    NSMinX(visibleRect),NSMinY(visibleRect),NSWidth(visibleRect),NSHeight(visibleRect));
            }
        }
        for (NSValue *value in CjguiEffectiveTransferTextSelectionRects(ctx, node)) {
            NSRect visibleRect = NSIntersectionRect(value.rectValue, clip);
            if (!NSIsEmptyRect(visibleRect)) {
                nodeProxy++;
                if (continuous) fprintf(stderr,"CJGUI_TEXT_SURFACE_RECT mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu kind=proxy rect=%.2f,%.2f,%.2f,%.2f\n",
                    (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                    (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                    (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                    NSMinX(visibleRect),NSMinY(visibleRect),NSWidth(visibleRect),NSHeight(visibleRect));
            }
        }
        NSRect rawCaret = node.textCaretRect;
        NSRect effectiveCaret = CjguiEffectiveTransferTextCaretRect(ctx, node);
        BOOL rawCaretNonempty = !NSIsEmptyRect(rawCaret);
        BOOL effectiveCaretNonempty = !NSIsEmptyRect(NSIntersectionRect(effectiveCaret, clip));
        BOOL caret = !node.textCaretHidden && effectiveCaretNonempty;
        declared += nodeDeclared; proxyRects += nodeProxy; carets += caret;
        if (continuous) {
            NSRect bounds = CjguiComposableVisualNodeRect(node);
            fprintf(stderr,"CJGUI_TEXT_SURFACE_BOUNDS mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu bounds=%.2f,%.2f,%.2f,%.2f\n",
                (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                NSMinX(bounds),NSMinY(bounds),NSWidth(bounds),NSHeight(bounds));
        }
        // This is bounded by the materialized scene. No owner read or mutable
        // attributed graph is touched; hashes identify the frozen paint inputs.
        fprintf(stderr,"CJGUI_TEXT_SURFACE_NODE mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu resource=%lld projection=%llu body_hash=%llu runs_hash=%llu declared=%lu proxy=%lu raw_caret_nonempty=%u caret_declared=%u caret_hidden=%u effective_caret_nonempty=%u raw_caret=%.2f,%.2f,%.2f,%.2f caret=%u\n",
            (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
            (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
            (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
            (long long)node.node.resourceId,(unsigned long long)node.node.projectionVersion,
            (unsigned long long)CjguiEffectHashString(1469598103934665603ull,node.value),
            (unsigned long long)CjguiEffectHashString(1469598103934665603ull,node.styleRunsSignature),
            (unsigned long)nodeDeclared,(unsigned long)nodeProxy,rawCaretNonempty,
            node.textCaretIsDeclared,node.textCaretHidden,effectiveCaretNonempty,
            NSMinX(rawCaret),NSMinY(rawCaret),NSWidth(rawCaret),NSHeight(rawCaret),caret);
    }
    CjguiTraceAcceptedCaretInstalledLink(ctx,frameIndex);
    fprintf(stderr,"CJGUI_TEXT_SURFACE_ENCODED mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu proxy_generation=%llu selection_revision=%llu key_window=%u window_visible=%u window_miniaturized=%u app_active=%u proxy_first_responder=%u visible_nodes=%lu declared_rects=%lu proxy_rects=%lu visible_carets=%lu presentation=unobserved\n",
        (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
        (unsigned long long)transfer,(unsigned long long)ctx.installedRangeProxyGeneration,
        (unsigned long long)revision,keyWindow,windowVisible,windowMiniaturized,appActive,
        proxyFirstResponder,(unsigned long)visible,(unsigned long)declared,
        (unsigned long)proxyRects,(unsigned long)carets);
}


// All AppKit work happens while A is still the accepted input graph. Once the
// preflight succeeds, publication has no call out to AppKit, no event pumping,
// no owner callback and no fallible restoration. Cancellation and commit are
// ordered by the existing atomic decision cell; the owner never holds its lock
// while this main-thread operation prepares or publishes the adapter.
static CjguiPreparedTextNodeLayout *CjguiSelectionBRetiredAInputLayout(
    CjguiSelectionTransferCapsule *capsule, CJGuiInternalComposableSceneOverlay *detachedOverlay,
    CjguiTextPreparationWorkerInput *input) {
    if (!capsule || !detachedOverlay || !input || capsule.aNodeId != input.nodeId ||
        capsule.aResourceId != input.node.resourceId || capsule.aNodeKind != input.nodeKind ||
        ![capsule.aBody.string isEqualToString:input.body]) return nil;
    CJGuiInternalComposableInputProxy *proxy = (id)detachedOverlay.inputProxy;
    if (!proxy || ![proxy.textStorage isEqualToAttributedString:input.sourceAttributedBody]) return nil;
    CjguiPreparedTextNodeLayout *layout = CjguiTextLayoutWrapExisting(
        proxy.textStorage, proxy.layoutManager, proxy.textContainer, input.textRect);
    return CjguiSelectionBSpareLayoutMatches(layout, input) ? layout : nil;
}

static void CjguiCancelSelectionTransferBPreparation(CjguiSelectionTransferCapsule *capsule) {
    CjguiSelectionTransferBPreparation *b = capsule.bPreparation;
    if (!b) return;
    b.cancelled = YES;
    CjguiCancelTextPreparationWorker(b.admission);
    CJGuiInternalComposableSceneOverlay *prepared = b.preparedOverlay ?: capsule.preparedOverlay;
    if (prepared && prepared.inputProxy != capsule.overlay.inputProxy) {
        [prepared.inputScrollProxy removeFromSuperview];
        prepared.inputProxy.delegate = nil;
        ((CJGuiInternalComposableInputProxy *)prepared.inputProxy).composableOverlay = nil;
    }
    if (b.acceptedTarget &&
        b.acceptedTarget.preparedTextLayout == b.sourceLayout)
        b.acceptedTarget.preparedTextLayout = b.previousTargetLayout;
    if (b.reusedSpare) b.reusedSpare.inUse = NO;
    b.sourceLayout = nil;
    b.painter = nil;
    b.preparedOverlay = nil;
    b.acceptedTarget = nil;
    capsule.preparedOverlay = nil;
    capsule.bPreparation = nil;
}

static _Atomic uint64_t gCjguiNextSelectionBPreparationIdentity = 1;

// Every adapter uses the same plain-input policy, including a newly adopted
// worker graph. NSTextView's defaults enable independent document analysis;
// those defaults must not return when only the backing TextKit graph changes.
// This changes input capabilities, not the prepared attributed text or layout.
static void CjguiConfigurePlainTextInputProxy(NSTextView *proxy) {
    proxy.richText = NO;
    proxy.usesRuler = NO;
    proxy.continuousSpellCheckingEnabled = NO;
    proxy.grammarCheckingEnabled = NO;
    proxy.allowsUndo = NO;
    proxy.automaticSpellingCorrectionEnabled = NO;
    proxy.automaticTextReplacementEnabled = NO;
    proxy.automaticQuoteSubstitutionEnabled = NO;
    proxy.automaticDashSubstitutionEnabled = NO;
}
