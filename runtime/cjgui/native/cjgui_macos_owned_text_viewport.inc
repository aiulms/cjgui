// Read and move the active owned text viewport.

static BOOL CjguiOwnedMultilineViewportBindingMatches(CJGuiInternalSession *ctx,
    uint64_t scene, uint64_t nodeId, int64_t resource, uint64_t binding) {
    return ctx && !ctx.destroyed && ctx.window && ctx.composableSceneVersion == scene &&
        binding && ctx.ownedTextSessionBindingEpoch == binding && ctx.ownedTextSessionNodeId == nodeId &&
        ctx.ownedTextSessionResourceId == resource &&
        ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        !CjguiSourceInstallPending(ctx);
}

static CJGuiInternalComposableSceneNode *CjguiOwnedMultilineViewportTarget(CJGuiInternalSession *ctx,
    uint64_t scene, uint64_t nodeId, int64_t resource, uint64_t binding) {
    if (!CjguiOwnedMultilineViewportBindingMatches(ctx, scene, nodeId, resource, binding)) return nil;
    // activeFocusableNode resolves inside the accepted overlay. A retained
    // node's payload projection can precede this exact accepted scene.
    CJGuiInternalComposableSceneNode *target = [ctx.composableSceneOverlay activeFocusableNode];
    if (!target || target.node.nodeId != nodeId || target.node.resourceId != resource ||
        target.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return nil;
    return target;
}

static uint8_t CjguiReadOwnedMultilineViewportOnMain(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, double *offset, double *extent, double *content) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneNode *node = CjguiOwnedMultilineViewportTarget(ctx, scene, nodeId, resource, binding);
    BOOL available = node && [ctx.composableSceneOverlay readOwnedMultilineViewportForNode:node
        offset:offset extent:extent content:content];
    if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE")) {
        static NSUInteger remaining = 64;
        static char previous[512];
        if (remaining > 0) {
            CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
            CJGuiInternalComposableSceneNode *active = [overlay activeFocusableNode];
            char line[512];
            snprintf(line, sizeof(line), "available=%d wanted=%llu:%lld:%llu owned=%llu:%lld:%llu active=%llu:%lld kind=%u/%u scene_equal=%d projection_equal=%d chars=%lu/%lu text_equal=%d marked=%d terminal=%d height=%d:%.1f metrics=%.1f:%.1f:%.1f",
                available, (unsigned long long)nodeId, (long long)resource, (unsigned long long)binding,
                (unsigned long long)ctx.ownedTextSessionNodeId, (long long)ctx.ownedTextSessionResourceId,
                (unsigned long long)ctx.ownedTextSessionBindingEpoch,
                (unsigned long long)active.node.nodeId, (long long)active.node.resourceId,
                (unsigned)ctx.ownedTextSessionNodeKind, (unsigned)active.node.nodeKind,
                ctx.composableSceneVersion == scene, active.node.projectionVersion == scene,
                (unsigned long)overlay.inputProxy.string.length, (unsigned long)active.value.length,
                [overlay.inputProxy.string isEqualToString:active.value], overlay.inputProxy.hasMarkedText,
                overlay.compositionTerminalInFlight, overlay.activeTextHasExactContentHeight,
                overlay.activeTextKnownContentHeight,
                available ? *offset : 0.0, available ? *extent : 0.0, available ? *content : 0.0);
            if (strcmp(previous, line) != 0) {
                remaining--;
                strlcpy(previous, line, sizeof(previous));
                fprintf(stderr, "CJGUI_SOURCE_VIEWPORT scene=%llu:%llu:%llu %s\n",
                    (unsigned long long)scene, (unsigned long long)ctx.composableSceneVersion,
                    (unsigned long long)active.node.projectionVersion, line);
            }
        }
    }
    return available;
}

uint8_t cjgui_internal_renderer_owned_multiline_viewport(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, double *offset, double *extent, double *content) {
    if (!offset || !extent || !content) return 0;
    if (CjguiIsMainThread()) {
        return CjguiReadOwnedMultilineViewportOnMain(session, scene, nodeId, resource, binding, offset, extent, content);
    }
    if (!gCjguiMainThreadDispatchEnabled) return 0;
    __block uint8_t available = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        available = CjguiReadOwnedMultilineViewportOnMain(session, scene, nodeId, resource, binding, offset, extent, content);
    });
    return available;
}

static uint8_t CjguiScrollOwnedMultilineViewportOnMain(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, double offset) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneNode *node = CjguiOwnedMultilineViewportTarget(ctx, scene, nodeId, resource, binding);
    if (!node) return 0;
    double current = 0.0, extent = 0.0, content = 0.0;
    if (![ctx.composableSceneOverlay readOwnedMultilineViewportForNode:node offset:&current
        extent:&extent content:&content]) return 0;
    double target = MIN(MAX(0.0, offset), MAX(0.0, content - extent));
    [ctx.composableSceneOverlay scrollActiveMultiline:node deltaY:current - target];
    return 1;
}

uint8_t cjgui_internal_renderer_scroll_owned_multiline_viewport(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, double offset) {
    if (!isfinite(offset)) return 0;
    if (CjguiIsMainThread()) {
        return CjguiScrollOwnedMultilineViewportOnMain(session, scene, nodeId, resource, binding, offset);
    }
    if (!gCjguiMainThreadDispatchEnabled) return 0;
    __block uint8_t applied = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        applied = CjguiScrollOwnedMultilineViewportOnMain(session, scene, nodeId, resource, binding, offset);
    });
    return applied;
}

static BOOL CjguiMultilineVisibleCharacters(NSLayoutManager *layout, NSTextContainer *container,
    NSRect visible, NSUInteger length, int64_t *start, int64_t *end) {
    NSRange glyphs = [layout glyphRangeForBoundingRectWithoutAdditionalLayout:visible inTextContainer:container];
    if (glyphs.location == NSNotFound || glyphs.length == 0) return NO;
    NSRange characters = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    if (characters.location == NSNotFound || characters.location > length ||
        characters.length > length - characters.location) return NO;
    *start = (int64_t)characters.location;
    *end = (int64_t)NSMaxRange(characters);
    return YES;
}

// A toolbar or sidebar can own keyboard focus while the accepted multiline
// text is still visible. Read its retained paint layout with no responder or
// selection changes. Scroll and input still require their existing proofs.
static BOOL CjguiReadPassiveMultilineSourceViewport(CJGuiInternalSession *ctx,
    uint64_t nodeId, int64_t resource, double *offset, int64_t *start, int64_t *end) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || overlay.window != ctx.window || overlay.compositionTerminalInFlight) return NO;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || node.node.resourceId != resource ||
            node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) continue;
        if (![overlay.nodes containsObject:node] || !node.value) return NO;
        NSRect clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), overlay.bounds);
        NSRect nodeRect = CjguiComposableVisualNodeRect(node);
        if (NSIsEmptyRect(NSIntersectionRect(clip, nodeRect))) return NO;
        if (node.value.length == 0) {
            *offset = 0;
            *start = 0;
            *end = 0;
            return YES;
        }
        CjguiPreparedTextNodeLayout *paint = node.textVisibilityRasterLayout;
        if (!paint || !paint.layoutManager || !paint.container ||
            ![paint.storage.string isEqualToString:node.value] ||
            !isfinite(paint.sourceScroll) || paint.sourceScroll < 0 ||
            (!node.textTexture && node.textTileTextures.count == 0)) return NO;
        NSRect textRect = NSOffsetRect(paint.textRect, NSMinX(nodeRect), NSMinY(nodeRect));
        NSRect coverage = NSOffsetRect(node.textTextureRect,
            NSMinX(nodeRect) - node.textTileLayoutOrigin.x,
            NSMinY(nodeRect) - node.textTileLayoutOrigin.y);
        NSRect visible = NSIntersectionRect(NSIntersectionRect(textRect, clip), coverage);
        if (NSIsEmptyRect(visible)) return NO;
        visible = NSOffsetRect(visible, -NSMinX(textRect), paint.sourceScroll - NSMinY(textRect));
        if (!CjguiMultilineVisibleCharacters(paint.layoutManager, paint.container,
            visible, node.value.length, start, end)) return NO;
        *offset = paint.sourceScroll;
        return YES;
    }
    return NO;
}

static uint8_t CjguiOwnedMultilineSourceViewportOnMain(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, int64_t reveal,
    double *offset, int64_t *start, int64_t *end) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneNode *node = CjguiOwnedMultilineViewportTarget(ctx, scene, nodeId, resource, binding);
    if (!node) {
        BOOL available = reveal == -1 && CjguiOwnedMultilineViewportBindingMatches(ctx, scene, nodeId, resource, binding) &&
            CjguiReadPassiveMultilineSourceViewport(ctx, nodeId, resource, offset, start, end);
        if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE"))
            fprintf(stderr, "CJGUI_SOURCE_PASSIVE_VIEWPORT scene=%llu binding=%llu node=%llu available=%d range=%lld:%lld\n",
                (unsigned long long)scene, (unsigned long long)binding, (unsigned long long)nodeId,
                available, available ? (long long)*start : -1ll, available ? (long long)*end : -1ll);
        return available;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    double extent = 0.0, content = 0.0;
    if (![overlay readOwnedMultilineViewportForNode:node offset:offset extent:&extent content:&content]) return 0;
    NSRect textRect = NSInsetRect(CjguiComposableRect(node, overlay), 7.0, 6.0);
    NSRect clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), overlay.bounds);
    NSRect visible = NSIntersectionRect(textRect, clip);
    if (NSIsEmptyRect(visible)) return 0;
    NSUInteger length = overlay.inputProxy.string.length;
    if (reveal >= 0 && (uint64_t)reveal > length) return 0;
    if (length == 0) {
        *start = 0;
        *end = 0;
        return 1;
    }

    NSLayoutManager *layout = overlay.inputProxy.layoutManager;
    NSTextContainer *container = overlay.inputProxy.textContainer;
    if (reveal >= 0) {
        NSUInteger character = MIN((NSUInteger)reveal, length - 1);
        NSUInteger glyph = [overlay activeGlyphIndexForCharacter:character layoutManager:layout];
        if (glyph == NSNotFound) return 0;
        NSRect line = [overlay activeLineFragmentForGlyph:glyph layoutManager:layout];
        if ((NSUInteger)reveal == length && layout.extraLineFragmentTextContainer == container &&
            !NSIsEmptyRect(layout.extraLineFragmentRect)) {
            line = layout.extraLineFragmentRect;
        }
        if (NSIsEmptyRect(line)) return 0;
        double target = MIN(MAX(0.0, NSMinY(line)), MAX(0.0, content - extent));
        [overlay scrollActiveMultiline:node deltaY:*offset - target];
        *offset = [overlay multilineScrollOffsetForNode:node];
    }
    // The text view may be taller than a surrounding scroll area. Report
    // the accepted ancestor clip in TextKit coordinates, not the mirror.
    visible = NSOffsetRect(visible, -NSMinX(textRect), *offset - NSMinY(textRect));
    return CjguiMultilineVisibleCharacters(layout, container, visible, length, start, end);
}

uint8_t cjgui_internal_renderer_owned_multiline_source_viewport(uint64_t session, uint64_t scene,
    uint64_t node, int64_t resource, uint64_t binding, int64_t reveal,
    double *offset, int64_t *start, int64_t *end) {
    if (!offset || !start || !end || reveal < -1) return 0;
    if (CjguiIsMainThread()) {
        return CjguiOwnedMultilineSourceViewportOnMain(session, scene, node, resource, binding, reveal,
            offset, start, end);
    }
    if (!gCjguiMainThreadDispatchEnabled) return 0;
    __block uint8_t available = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        available = CjguiOwnedMultilineSourceViewportOnMain(session, scene, node, resource, binding, reveal,
            offset, start, end);
    });
    return available;
}

static CjguiDetachedSourceReading *CjguiMakeDetachedSourceReading(CJGuiInternalComposableSceneOverlay *overlay,
    CJGuiInternalComposableSceneNode *node, uint64_t lease, NSString *value) {
    NSRect rect = NSInsetRect(CjguiComposableRect(node, overlay), 7.0, 6.0);
    if (NSWidth(rect) <= 0 || NSHeight(rect) <= 0 ||
        !NSContainsRect(CjguiComposableVisualClipBounds(node), rect)) return nil;
    CjguiDetachedSourceReading *view = [[CjguiDetachedSourceReading alloc] initWithFrame:rect];
    view.lease = lease;
    view.binding = overlay.session.ownedTextSessionBindingEpoch;
    view.transfer = overlay.session.selectionReceiptTransferId;
    view.nodeId = node.node.nodeId;
    view.resource = node.node.resourceId;
    view.borderType = NSNoBorder;
    view.hasHorizontalScroller = NO;
    view.hasVerticalScroller = NO;
    view.verticalScrollElasticity = NSScrollElasticityNone;
    NSColor *background = [NSColor colorWithSRGBRed:node.node.fillRed green:node.node.fillGreen
        blue:node.node.fillBlue alpha:1.0];
    view.backgroundColor = background;
    NSTextView *text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, rect.size.width, rect.size.height)];
    text.editable = NO;
    text.selectable = NO;
    text.richText = NO;
    text.drawsBackground = YES;
    text.backgroundColor = background;
    text.textContainerInset = NSZeroSize;
    text.textContainer.containerSize = NSMakeSize(rect.size.width, CGFLOAT_MAX);
    text.textContainer.widthTracksTextView = NO;
    text.textContainer.heightTracksTextView = NO;
    text.textContainer.lineFragmentPadding = 0;
    NSColor *foreground = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
        blue:node.node.textBlue alpha:1.0];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSDictionary *style = CjguiComposableTypographyAttributesForNode(@{
        NSFontAttributeName: CjguiComposableFont(node), NSForegroundColorAttributeName: foreground,
        NSParagraphStyleAttributeName: paragraph }, node);
    [text.textStorage setAttributedString:[[NSAttributedString alloc] initWithString:value attributes:style]];
    [text.layoutManager ensureLayoutForTextContainer:text.textContainer];
    CGFloat height = MAX(NSHeight(rect), ceil(NSHeight([text.layoutManager usedRectForTextContainer:text.textContainer])));
    [text setFrameSize:NSMakeSize(rect.size.width, height)];
    view.documentView = text;
    return view;
}

uint8_t cjgui_internal_renderer_detached_source_viewport(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, uint64_t lease, const uint8_t *utf8,
    uint64_t byteCount, int64_t reveal, double *offset, int64_t *start, int64_t *end) {
    if (!lease || !offset || !start || !end || reveal < -1 || byteCount > 32768 ||
        (utf8 != NULL) != (byteCount != 0)) return 0;
    NSString *value = utf8 ? [[NSString alloc] initWithBytes:utf8 length:(NSUInteger)byteCount encoding:NSUTF8StringEncoding] : nil;
    if (utf8 && !value.length) return 0;
    CjguiInternalRendererStatus status = CjguiInstalledRangeRunOnMainNamed(session, __func__,
        ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneNode *node = CjguiOwnedMultilineViewportTarget(ctx, scene, nodeId, resource, binding);
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!node || !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText ||
            !CjguiInstalledRangeBasisMatchesActual(ctx, overlay)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiDetachedSourceReading *view = [overlay currentDetachedSourceReading];
        if (value) {
            if (view.clickSequence || !ctx.selectionReceiptTransferId) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            view = CjguiMakeDetachedSourceReading(overlay, node, lease, value);
        }
        if (!view || view.lease != lease) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSTextView *text = (NSTextView *)view.documentView;
        NSLayoutManager *layout = text.layoutManager;
        NSUInteger length = text.string.length;
        if (reveal > (int64_t)length || !length) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        if (value) {
            [overlay dismissDetachedSourceReading];
            overlay.detachedSourceReading = view;
            [overlay addSubview:view positioned:NSWindowAbove relativeTo:nil];
        }
        if (reveal >= 0) {
            NSUInteger glyph = [layout glyphIndexForCharacterAtIndex:MIN((NSUInteger)reveal, length - 1)];
            NSRect line = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
            [view scrollToReadingOffset:NSMinY(line)];
        }
        NSRect visible = view.contentView.bounds;
        NSRange glyphs = [layout glyphRangeForBoundingRectWithoutAdditionalLayout:visible inTextContainer:text.textContainer];
        if (glyphs.location == NSNotFound || !glyphs.length) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        NSRange characters = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
        if (characters.location == NSNotFound || NSMaxRange(characters) > length)
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        *offset = NSMinY(visible);
        *start = (int64_t)characters.location;
        *end = (int64_t)NSMaxRange(characters);
        if (value && getenv("CJGUI_SOURCE_VIEWPORT_TRACE"))
            fprintf(stderr, "CJGUI_DETACHED_SOURCE_READING lease=%llu scene=%llu binding=%llu transfer=%llu bytes=%llu\n",
                (unsigned long long)lease, (unsigned long long)scene, (unsigned long long)binding,
                (unsigned long long)view.transfer, (unsigned long long)byteCount);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
    return status == CJGUI_INTERNAL_RENDERER_OK ? 1 : 0;
}

void cjgui_internal_renderer_clear_detached_source_viewport(uint64_t session, uint64_t lease) {
    (void)CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (overlay.detachedSourceReading.lease == lease) [overlay dismissDetachedSourceReading];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_reveal_owned_multiline_selection(uint64_t session,
    uint64_t scene, uint64_t nodeId, int64_t resource, uint64_t binding,
    uint64_t transfer, uint64_t proxyGeneration, uint64_t selectionRevision) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CJGuiInternalComposableSceneNode *node = CjguiOwnedMultilineViewportTarget(ctx, scene, nodeId, resource, binding);
        CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
        if (!node || !transfer || ctx.selectionReceiptTransferId != transfer ||
            basis.selectionTransferId != transfer || basis.proxyGeneration != proxyGeneration ||
            basis.selectionRevision != selectionRevision || overlay.installedRangeSelectionRevision != selectionRevision ||
            ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
            !CjguiInstalledRangeBasisMatchesActual(ctx, overlay)) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        NSRange current = overlay.inputProxy.selectedRange;
        if (current.location != basis.actualSelectionStart16 || NSMaxRange(current) != basis.actualSelectionEnd16) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        double before = 0.0, extent = 0.0, content = 0.0;
        if (![overlay readOwnedMultilineViewportForNode:node offset:&before extent:&extent content:&content]) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        [overlay revealActiveMultilineCaret:node];
        double after = [overlay multilineScrollOffsetForNode:node];
        // The newly installed range can already be in view. Refresh its
        // decorations even when the reveal does not move the viewport.
        if (after != before || current.length > 0) {
            [overlay refreshGpuTextForActiveInput];
            [overlay setNeedsDisplay:YES];
            if (!overlay.activeTextTexturePreparationFailed) [overlay scheduleAcceptedScenePresent];
        }
        if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE")) {
            fprintf(stderr, "CJGUI_OWNED_MULTILINE_REVEAL transfer=%llu binding=%llu selection=%lu:%lu offset=%.2f:%.2f\n",
                (unsigned long long)transfer, (unsigned long long)binding,
                (unsigned long)current.location, (unsigned long)NSMaxRange(current), before, after);
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
