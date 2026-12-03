static CjguiTextPreparationWorkerInput *CjguiCreateTextPreparationWorkerInput(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *body, NSString *encodedRuns,
    uint64_t *outReservedBytes) {
    if (outReservedBytes) *outReservedBytes = 0;
    if (!ctx || !preparation || !node || !body || body.length < 1024 ||
        body.length > CjguiTextPreparationWorkerMaxUtf16Length ||
        (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
         node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ||
        !CjguiTextPreparationRawGeometryVisible(node)) return nil;
    const char *utf8 = body.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : NSUIntegerMax;
    if (!utf8 || utf8Length > 65536) return nil;
    NSData *decoded = CjguiComposableDecodeStyleRuns(encodedRuns ?: @"");
    uint64_t styleRunCount = decoded.length / sizeof(CjguiInternalTextStyleRun);
    uint64_t estimate = (uint64_t)body.length * 256u + (uint64_t)utf8Length +
        styleRunCount * 2048u + 262144u + [encodedRuns lengthOfBytesUsingEncoding:NSUTF8StringEncoding] +
        [CjguiReadonlyMetricSignature(node,body,preparation.scale) lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (estimate > CjguiTextPreparationWorkerMaxBytesPerJob) return nil;

    NSRect bounds = NSMakeRect(0.0, 0.0, node.node.width, node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    if (NSIsEmptyRect(textRect) || NSWidth(textRect) <= 0 || NSHeight(textRect) <= 0) return nil;
    NSFont *font = CjguiComposableFont(node);
    if (!font) return nil;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
    NSColor *color = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
        blue:node.node.textBlue alpha:1.0];
    NSMutableDictionary *attributes = [@{NSFontAttributeName: font,
        NSForegroundColorAttributeName: color,
        NSParagraphStyleAttributeName: paragraph} mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && node.node.textOverflow == 1)
        attributes[CjguiDeclaredPaintFontAttribute] = font;
    NSData *rasterRuns = CjguiComposableRasterStyleRunData(node, decoded);
    NSAttributedString *attributed = nil;
    if (rasterRuns.length >= sizeof(CjguiInternalTextStyleRun)) {
        attributed = CjguiComposableAttributedText(node, body, attributes,
            (const CjguiInternalTextStyleRun *)rasterRuns.bytes,
            (uint32_t)(rasterRuns.length / sizeof(CjguiInternalTextStyleRun)));
    } else {
        attributed = [[NSAttributedString alloc] initWithString:body attributes:attributes];
    }
    if (!attributed || ![attributed.string isEqualToString:body]) return nil;

    CjguiTextPreparationWorkerInput *input = [CjguiTextPreparationWorkerInput new];
    input.sessionToken = preparation.sessionToken;
    input.sessionGeneration = preparation.sessionGeneration;
    input.preparationId = preparation.preparationId;
    input.baseSceneVersion = preparation.baseSceneVersion;
    input.projectionVersion = preparation.projectionVersion;
    input.bindingEpoch = preparation.bindingEpoch;
    input.nodeId = node.node.nodeId;
    input.nodeKind = node.node.nodeKind;
    input.node = node.node;
    input.geometry = node.geometry;
    input.body = body;
    input.baseFont = font;
    input.fontResourceLeases = node.baseFontLease ?
        [(node.runFontLeases ?: @[]) arrayByAddingObject:node.baseFontLease] : (node.runFontLeases ?: @[]);
    input.extentAttributes = attributes;
    input.sourceAttributedBody = attributed;
    input.styleRunsSignature = encodedRuns;
    input.metricSignature = CjguiReadonlyMetricSignature(node,body,preparation.scale);
    input.textRect = textRect;
    NSSize containerSize = textRect.size;
    // Freeze the same readonly overflow declaration used by the foreground
    // layout. Defaults and editable multiline input keep their original
    // wrapping/unbounded configuration. These values also belong to the
    // existing immutable worker identity, so changed limits cannot reuse it.
    input.sourceGraphConfigurationPresent = YES;
    input.containerPadding = 0.0;
    input.containerLineBreakMode = NSLineBreakByWordWrapping;
    input.containerMaximumNumberOfLines = CjguiReadonlyTextLineLimit(node.node);
    if (input.containerMaximumNumberOfLines > 0)
        input.containerLineBreakMode = node.node.textOverflow == 1
            ? NSLineBreakByTruncatingTail : NSLineBreakByClipping;
    input.containerHeightTracksTextView = NO;
    input.layoutAllowsNonContiguous = NO;
    input.layoutUsesFontLeading = YES;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        containerSize.height = CGFLOAT_MAX;
    }
    input.containerSize = containerSize;
    input.scale = preparation.scale;
    input.appearanceName = NSApp.effectiveAppearance.name ?: @"";
    if (outReservedBytes) *outReservedBytes = estimate;
    return input;
}

// Selection-only runs are painted from the candidate's own immutable TextKit
// layout. A nil result means that visible geometry could not be proved; the
// candidate must fail rather than display stale or partly updated selection.
static _Atomic(uint32_t) gCjguiSelectionDecorationNilTraceCount = 0;
static BOOL CjguiSelectionDecorationNilTraceHasCapacity(void) {
    const uint32_t capacity = 128;
    uint32_t current = atomic_load_explicit(&gCjguiSelectionDecorationNilTraceCount,
        memory_order_relaxed);
    while (current < capacity) {
        if (atomic_compare_exchange_weak_explicit(&gCjguiSelectionDecorationNilTraceCount,
            &current, current + 1, memory_order_relaxed, memory_order_relaxed)) return YES;
    }
    return NO;
}

static NSArray<NSValue *> *CjguiPreparedSelectionPaintRects(
    CjguiPreparedTextNodeLayout *prepared, NSRange characters,
    NSRect textRect, NSRect visible) {
    return CjguiPreparedSelectionPaintGeometry(prepared, characters, textRect, visible, YES).rects;
}

static NSArray<NSDictionary *> *CjguiComposableDeclaredSelectionDecorations(
    CJGuiInternalComposableSceneNode *node, NSData *decoded) {
#define CJGUI_TRACE_DECLARED_SELECTION_NIL(branchName, actualValue, expectedValue, detailA, detailB) do { \
    if ((getenv("CJGUI_CANDIDATE_FIRST_FAILURE") || getenv("CJGUI_TEXT_PREPARE_TRACE")) && \
        CjguiSelectionDecorationNilTraceHasCapacity()) \
        fprintf(stderr, "CJGUI_SELECTION_DECORATION_NIL branch=%s node=%llu actual=%llu expected=%llu " \
            "decoded_bytes=%lu run_count=%lu storage_chars=%lu glyphs=%lu container=%d " \
            "geometry=%lldx%lld detail_a=%llu detail_b=%llu\n", (branchName), \
            (unsigned long long)(node ? node.node.nodeId : 0), \
            (unsigned long long)(actualValue), (unsigned long long)(expectedValue), \
            (unsigned long)(decoded.length), \
            (unsigned long)(decoded.length / sizeof(CjguiInternalTextStyleRun)), \
            (unsigned long)node.preparedTextLayout.storage.string.length, \
            (unsigned long)node.preparedTextLayout.layoutManager.numberOfGlyphs, \
            node.preparedTextLayout.container != nil, (long long)node.node.width, \
            (long long)node.node.height, (unsigned long long)(detailA), \
            (unsigned long long)(detailB)); \
} while (0)
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !decoded.length) return @[];
    const CjguiInternalTextStyleRun *runs = decoded.bytes;
    NSUInteger count = decoded.length / sizeof(CjguiInternalTextStyleRun);
    BOOL hasSelection = NO;
    for (NSUInteger index = 0; index < count; index++) hasSelection |= runs[index].selectionBackground != 0;
    if (!hasSelection) return @[];
    // Clipped text deliberately owns no prepared glyph graph. A document-wide
    // source choice can still include it; only visible fragments need paint
    // geometry. This test uses accepted node/clip geometry and cannot trigger
    // measurement or borrow another fragment's layout.
    if (NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node, node.value))) return @[];
    CjguiPreparedTextNodeLayout *prepared = node.preparedTextLayout;
    if (!prepared.storage || !prepared.layoutManager || !prepared.container ||
        ![prepared.storage.string isEqualToString:node.value ?: @""]) {
        CJGUI_TRACE_DECLARED_SELECTION_NIL("layout_identity", prepared.storage != nil, 1,
            prepared.layoutManager != nil, prepared.container != nil);
        return nil;
    }
    NSString *body = prepared.storage.string;
    if (body.length == 0) return @[];
    NSMutableAttributedString *colors = [[NSMutableAttributedString alloc] initWithString:body];
    const char *utf8 = body.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : 0;
    for (NSUInteger index = 0; index < count; index++) {
        const CjguiInternalTextStyleRun *run = &runs[index];
        if (!run->selectionBackground) continue;
        NSUInteger start = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->start), body.length);
        NSUInteger end = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->end), body.length);
        if (end <= start) {
            CJGUI_TRACE_DECLARED_SELECTION_NIL("empty_span", end, start + 1, start, end);
            return nil;
        }
        NSColor *color = CjguiSelectionBackgroundColorForRun(run);
        if (!color) {
            CJGUI_TRACE_DECLARED_SELECTION_NIL("color_creation", 0, 1, index,
                (uint64_t)llround(run->backgroundAlpha * 1000000.0));
            if (getenv("CJGUI_CANDIDATE_FIRST_FAILURE") || getenv("CJGUI_TEXT_PREPARE_TRACE"))
                fprintf(stderr, "CJGUI_SELECTION_DECORATION_COLOR node=%llu run=%lu rgba=%.6f,%.6f,%.6f,%.6f\n",
                    (unsigned long long)node.node.nodeId, (unsigned long)index,
                    run->backgroundRed, run->backgroundGreen, run->backgroundBlue, run->backgroundAlpha);
            return nil;
        }
        [colors addAttribute:NSBackgroundColorAttributeName value:color range:NSMakeRange(start, end - start)];
    }
    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect textRect = NSOffsetRect(prepared.textRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect visible = NSIntersectionRect(textRect, CjguiComposableVisualClipBounds(node));
    if (NSIsEmptyRect(visible)) return @[];
    NSRect visibleLocal = NSOffsetRect(visible, -NSMinX(textRect), -NSMinY(textRect));
    NSLayoutManager *layout = prepared.layoutManager;
    NSRange visibleGlyphs = [layout glyphRangeForBoundingRect:visibleLocal inTextContainer:prepared.container];
    if (visibleGlyphs.length == 0) return @[];
    NSRange visibleCharacters = [layout characterRangeForGlyphRange:visibleGlyphs actualGlyphRange:NULL];
    visibleCharacters = NSIntersectionRange(visibleCharacters, NSMakeRange(0, body.length));
    NSMutableArray<NSDictionary *> *decorations = [NSMutableArray array];
    __block BOOL geometryFailed = NO;
    [colors enumerateAttribute:NSBackgroundColorAttributeName inRange:NSMakeRange(0, body.length) options:0
                    usingBlock:^(id color, NSRange characters, BOOL *stop) {
        if (!color || ![color isKindOfClass:NSColor.class] || *stop) return;
        CjguiSelectionPaintGeometry *geometry =
            CjguiPreparedSelectionPaintGeometry(prepared, characters, textRect, visible, YES);
        if (!geometry) { geometryFailed = YES; *stop = YES; return; }
        for (NSValue *rect in geometry.rects) {
            [decorations addObject:@{@"rect":rect, @"color":color}];
            if (decorations.count > 1024) { *stop = YES; break; }
        }
    }];
    if (geometryFailed || decorations.count > 1024)
        CJGUI_TRACE_DECLARED_SELECTION_NIL("rect_budget", decorations.count, 1024,
            visibleGlyphs.length, visibleCharacters.length);
#undef CJGUI_TRACE_DECLARED_SELECTION_NIL
    return geometryFailed || decorations.count > 1024 ? nil : [decorations copy];
}

static id<MTLTexture> CjguiRasterComposableTextTexture(CJGuiInternalMetalView *metalView,
                                                        CJGuiInternalComposableSceneNode *node,
                                                        CGFloat scaleX, CGFloat scaleY,
                                                        NSString *displayText,
                                                        NSRect textureRect,
                                                        uint64_t *outByteCount,
                                                        CjguiPreparedTextNodeLayout *prepared
#ifdef CJGUI_INTERNAL_TESTING
                                                        , CjguiInternalTextWorkReason reason
#endif
                                                        , const CjguiInternalTextStyleRun *styleRuns
                                                        , uint32_t styleRunCount
                                                        ) {
    if (outByteCount) *outByteCount = 0;
    uint64_t rasterStarted = CjguiMonotonicMicros();
    CJGuiInternalSession *diagnosticSession = CjguiLookupSession(metalView.sessionToken);
    BOOL diagnosticTiming = diagnosticSession && diagnosticSession.diagnosticTimingEnabled;
    uint64_t diagnosticRasterStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (!metalView.device || !node || node.node.width <= 0 || node.node.height <= 0) return nil;
    NSString *text = displayText ?: @"";
    if (text.length == 0 || node.node.textAlpha <= 0.0) return nil;
    NSUInteger width = 0, height = 0, bytesPerRow = 0;
    uint64_t byteCount = 0;
    if (NSIsEmptyRect(textureRect)) return nil;
    if (!CjguiCheckedComposableTextTextureBytes(NSWidth(textureRect), NSHeight(textureRect),
                                                scaleX, scaleY, &width, &height, &bytesPerRow, &byteCount)) return nil;
    // The AppKit bitmap and Metal upload share one bounded BGRA allocation.
    // Normalize premultiplied components in place before upload instead of
    // retaining a second full-sized conversion buffer.
    NSMutableData *bgra = [NSMutableData dataWithLength:(NSUInteger)byteCount];
    CjguiAddTextCpuScratch(metalView, bgra ? byteCount : 0);
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmapContext = colorSpace ? CGBitmapContextCreate(bgra.mutableBytes, width, height, 8, bytesPerRow,
        colorSpace, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little) : NULL;
    if (colorSpace) CGColorSpaceRelease(colorSpace);
    NSGraphicsContext *context = bitmapContext ? [NSGraphicsContext graphicsContextWithCGContext:bitmapContext flipped:YES] : nil;
    if (!bgra || !bitmapContext || !context) {
        if (bitmapContext) CGContextRelease(bitmapContext);
        CjguiDropTextCpuScratch(metalView, byteCount);
        return nil;
    }
    // A prepared painter already owns its immutable font and paint attributes.
    // Resolve the live-node fallback only when that path will actually draw.
    NSDictionary *attributes = nil;
    if (!prepared) {
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.lineBreakMode = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
            ? NSLineBreakByWordWrapping : (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
                ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
        paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
            ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
        paragraph.alignment = CjguiComposableContentTextAlignment(node);
        // Glyph textures are rasterized with an OPAQUE colour and the node's text
        // alpha is re-applied as a per-draw multiplier (CjguiEncodeMetalTexture).
        // This keeps the cached texture and the prepared layout valid across an
        // opacity animation instead of rebuilding TextKit and re-rasterizing every
        // frame; a static colour change still invalidates through the texture key.
        NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                                   blue:node.node.textBlue alpha:1.0];
        NSFont *baseFont = CjguiComposableFont(node);
        attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: baseFont,
                                      NSForegroundColorAttributeName: textColor,
                                      NSParagraphStyleAttributeName: paragraph }, node);
    }
    NSGraphicsContext *previousContext = NSGraphicsContext.currentContext;
    [NSGraphicsContext setCurrentContext:context];
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform scaleXBy:scaleX yBy:scaleY];
    // Keep the original node-local layout width.  Only the backing bitmap is
    // translated to the resolved visible tile, so line wrapping and selection
    // geometry do not reflow when an ancestor clip moves.
    [transform translateXBy:(NSMinX(textureRect) - (CGFloat)node.node.x) * -1.0
                       yBy:(NSMinY(textureRect) - (CGFloat)node.node.y) * -1.0];
    [transform concat];
    NSRect textRect = CjguiComposableContentTextRect(node);
#ifdef CJGUI_INTERNAL_TESTING
    // `drawWithRect` fuses layout and glyph drawing in one AppKit API, so this
    // interval is honest "draw-with-layout" work only. Splitting layout from
    // drawing requires the explicit TextKit path and is NOT claimed here.
    uint64_t drawStarted = CjguiMonotonicMicros();
#endif
    if (prepared) {
        // Shared-layout tile draw: the candidate prepared this node's TextKit
        // stack once, so this tile only draws the glyphs whose bounding rect
        // intersects it — no per-tile full-string layout.
        // textureRect is in scene coordinates; TextKit's container begins at
        // the node-local inset. Subtract both origins before selecting glyphs.
        // A sealed multiline layout may also carry a retained reading scroll:
        // the visible tile then starts that far into the container, and glyphs
        // paint shifted up by the same amount so the same lines stay visible.
        CGFloat paintScroll = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            isfinite(prepared.sourceScroll) ? MAX(0.0, prepared.sourceScroll) : 0.0;
        NSRect tileInContainer = NSMakeRect(textureRect.origin.x - (CGFloat)node.node.x - prepared.textRect.origin.x,
                                            textureRect.origin.y - (CGFloat)node.node.y - prepared.textRect.origin.y +
                                                paintScroll,
                                            textureRect.size.width, textureRect.size.height);
        NSRange glyphRange = [prepared.layoutManager
            glyphRangeForBoundingRect:tileInContainer inTextContainer:prepared.container];
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            // Match the focused tile path: glyphs may contribute only inside
            // the node's inset text area and this tile. Bitmap bounds alone
            // also admit antialias fringe outside the textRect.
            NSRect tileInNode = NSOffsetRect(textureRect,
                -(CGFloat)node.node.x, -(CGFloat)node.node.y);
            NSRect visibleTextRect = NSIntersectionRect(prepared.textRect, tileInNode);
            if (!NSIsEmptyRect(visibleTextRect)) NSRectClip(visibleTextRect);
        }
        // B4(2026-09-26, Sol consult): AppKit splits run backgrounds and glyphs into
        // TWO draw calls on NSLayoutManager. Drawing glyphs only silently dropped every
        // run-based paint on this shared-layout path -- selection background, caret tint,
        // inline-code background (pixel-identical screenshots even with an opaque red
        // selection run). Background first, then glyphs, same range and origin.
        CjguiDrawPreparedGlyphs(prepared,glyphRange,
            NSMakePoint(prepared.textRect.origin.x, prepared.textRect.origin.y - paintScroll));
    } else {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t drawStarted = CjguiMonotonicMicros();
#endif
    if (styleRunCount == 0) {
        // A scene node may carry its runs through the session table instead.
        CJGuiInternalSession *sessionContext = CjguiLookupSession(metalView.sessionToken);
        NSString *declaredRuns=node.styleRunsSignature ?: sessionContext.composableTextStyleRunsRaw[@(node.node.nodeId)];
        NSData *decoded = CjguiComposableDecodeStyleRuns(declaredRuns);
        if (getenv("PHAROS_TRACE_RUNS")) {
            fprintf(stderr, "PHAROS_RUNS_CONSUME node=%llu token=%llu bytes=%lu\n",
                    (unsigned long long)node.node.nodeId,
                    (unsigned long long)metalView.sessionToken, (unsigned long)decoded.length);
        }
        if (decoded.length > 0) {
            styleRuns = (const CjguiInternalTextStyleRun *)decoded.bytes;
            styleRunCount = (uint32_t)(decoded.length / sizeof(CjguiInternalTextStyleRun));
            // The runs are part of the texture key. Stamp them on the very node
            // being rasterized, so a run-only change (a caret mark, a tint, a new
            // bold span) invalidates the cached texture on the next frame.
            node.styleRunsSignature = declaredRuns;
        }
    }
    if (styleRunCount > 0) {
        NSData *rasterRuns = CjguiComposableRasterStyleRunData(node,
            [NSData dataWithBytes:styleRuns length:(NSUInteger)styleRunCount * sizeof(CjguiInternalTextStyleRun)]);
        NSAttributedString *attributed = CjguiComposableAttributedText(node, text, attributes,
            rasterRuns.bytes, (uint32_t)(rasterRuns.length / sizeof(CjguiInternalTextStyleRun)));
        [attributed drawWithRect:textRect
                         options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading];
    } else {
        // Unchanged single-style path: no attributed string is built at all.
        [text drawWithRect:textRect
                   options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                attributes:attributes];
    }
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextStaticDrawWithLayoutMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextStaticDrawWithLayoutMicros, CjguiMonotonicMicros() - drawStarted);
#endif
    }
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext setCurrentContext:previousContext];

    uint8_t *pixels = bgra.mutableBytes;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t normalizeStarted = CjguiMonotonicMicros();
#endif
    CjguiNormalizeTextBitmapBGRA(pixels, width, height, bytesPerRow);
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextNormalizeMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextNormalizeMicros, CjguiMonotonicMicros() - normalizeStarted);
#endif
    CGContextRelease(bitmapContext);
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                            width:width height:height mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t textureCreateStarted = CjguiMonotonicMicros();
#endif
    id<MTLTexture> texture = [metalView.device newTextureWithDescriptor:descriptor];
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextTextureCreateMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextTextureCreateMicros, CjguiMonotonicMicros() - textureCreateStarted);
#endif
    if (!texture) {
        CjguiDropTextCpuScratch(metalView, byteCount);
        return nil;
    }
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
    CjguiRecordTextWork(metalView, node.node.projectionVersion,
                        [displayText lengthOfBytesUsingEncoding:NSUTF8StringEncoding], reason);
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
    metalView.testComposableTextUploadCount = CjguiSaturatingAddU64(metalView.testComposableTextUploadCount, 1);
    metalView.testComposableTextUploadBytes = CjguiSaturatingAddU64(metalView.testComposableTextUploadBytes, byteCount);
    metalView.testComposableTextUploadMicros = CjguiSaturatingAddU64(metalView.testComposableTextUploadMicros,
                                                                       uploadEnded - uploadStarted);
#endif
    CjguiDropTextCpuScratch(metalView, byteCount);
    if (outByteCount) *outByteCount = byteCount;
    return texture;
}

static CjguiInternalRendererStatus CjguiCandidateFailure(CJGuiInternalSession *ctx,
    CjguiInternalRendererStatus status, const char *branch, uint64_t actual, uint64_t expected);

static id<MTLTexture> CjguiComposableTextTexture(CJGuiInternalMetalView *metalView,
                                                  CJGuiInternalComposableSceneNode *node,
                                                  CGFloat scaleX, CGFloat scaleY,
                                                  NSString *displayText
#ifdef CJGUI_INTERNAL_TESTING
                                                  , CjguiInternalTextWorkReason reason
#endif
                                                  ) {
    CJGuiInternalSession *candidateCtx = metalView
        ? CjguiLookupSession(metalView.sessionToken) : nil;
#define CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE(name, actualValue, expectedValue) do { \
    char candidateFailureBranch[128]; \
    snprintf(candidateFailureBranch, sizeof(candidateFailureBranch), "%s/node=%llu", (name), \
        (unsigned long long)(node ? node.node.nodeId : 0)); \
    (void)CjguiCandidateFailure(candidateCtx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, \
        candidateFailureBranch, (uint64_t)(actualValue), (uint64_t)(expectedValue)); \
} while (0)
    NSRect textureRect = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(textureRect)) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.empty_rect", 0, 1);
        return nil;
    }
    NSString *key = CjguiComposableTextTextureKey(node, scaleX, scaleY, displayText, textureRect);
    if (key.length == 0) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.empty_key", key.length, 1);
        return nil;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(textureRect,
        CjguiComposableTextNodeLayoutRect(node), scaleX, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.no_tiles", tiles.count, plannedBytes);
        return nil;
    }
    // M1（resize 层失效）：tile 覆盖提前复用同样要求**容器宽度未变**——同文字
    // 改宽时 tile 纹理可逐像素复用，但持留排版必须按新宽度重排，否则几何查询
    // 以旧宽度排版作答。
    CjguiTextRasterSourceCredential *retainedSource =
        CjguiRetainedLayoutRasterSource(node, scaleX, displayText, textureRect, tiles);
    BOOL retainedSourceMatches = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, retainedSource);
    if (retainedSourceMatches && CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scaleX)) {
        CjguiAdoptRetainedTextRasterSource(node, retainedSource, tiles);
        id<MTLTexture> retainedTexture = node.textTexture ?: node.textTileTextures.firstObject;
        if (!retainedTexture) {
            CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.covered_resource_nil",
                node.textTileTextures.count, 1);
            return nil;
        }
        return retainedTexture;
    }
    NSMutableArray<id<MTLTexture>> *prepared = [NSMutableArray arrayWithCapacity:tiles.count];
    uint64_t actualBytes = 0;
    // Multiline text uses one candidate-scoped TextKit layout regardless of
    // tile count. Otherwise a narrow single tile takes drawWithRect's full
    // document layout while the same node split into two tiles stays bounded.
    // Small single-tile controls retain their fused drawWithRect path.
    // 2026-09-26(B2):**所有文本节点一律准备并持留排版产物** —— 契约要求几何查询
    // "取自绘制实际使用的 accepted 排版、且查询不重排",故每个文本节点都必须有可查索引;
    // 原先只覆盖多行 / 多 tile,导致单 tile 文本走 drawWithRect、查询恒得 GEOMETRY_EMPTY(实测 2 MiB 夹具)。
    BOOL needsSharedLayout = YES;
    // M1（resize 层失效）：持留排版只在**容器宽度未变**时复用——缓存键含文字/
    // 样式/缩放但不含节点宽度，同文字改宽（resize）会把旧宽度排的版当当前事实
    // 回答（native 反例：宽 160→320 后同字节区段行数不变）。
    CGFloat reusedContentWidth = 0.0;
    if (node.preparedTextLayout.container) {
        NSRect reuseBounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
        CGFloat reuseInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        reusedContentWidth = NSWidth(NSInsetRect(reuseBounds, 7.0, reuseInset));
    }
    CjguiPreparedTextNodeLayout *sharedLayout =
        ([node.textTextureCacheKey isEqualToString:key] && node.preparedTextLayout.container &&
         fabs(node.preparedTextLayout.container.size.width - reusedContentWidth) < 0.001)
        ? node.preparedTextLayout : nil;
    if (!sharedLayout) sharedLayout=CjguiReusableReadonlyLayout(node,displayText,scaleX);
    if (!sharedLayout) sharedLayout = needsSharedLayout ?
        CjguiPrepareTextNodeLayout(node, displayText, scaleX,
            CjguiComposableDecodeStyleRuns(
                [CjguiLookupSession(metalView.sessionToken) composableTextStyleRunsRaw][@(node.node.nodeId)]),
            CjguiLookupSession(metalView.sessionToken)) : nil;
#ifdef CJGUI_INTERNAL_TESTING
    if (needsSharedLayout && metalView.testForceSharedTextLayoutNilOnce) {
        metalView.testForceSharedTextLayoutNilOnce = NO;
        sharedLayout = nil;
    }
#endif
    if (needsSharedLayout && !sharedLayout) {
        NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
        CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
        // An empty inset has no glyphs to prepare. For a drawable text area,
        // nil means preparation failed: reject the candidate instead of
        // silently switching the multiline node to per-tile drawWithRect.
        if (!NSIsEmptyRect(textRect) && textRect.size.width > 0 && textRect.size.height > 0) {
            CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.layout_prepare_nil",
                (uint64_t)node.node.width, (uint64_t)node.node.height);
            return nil;
        }
    }
    CjguiTextRasterSourceCredential *candidateSource = sharedLayout
        ? CjguiReadonlyRasterCredential(node,sharedLayout,displayText,scaleX,textureRect,tiles) : nil;
    CjguiPreparedTextNodeLayout *sealedRasterLayout = candidateSource
        ? CjguiCreateSealedRasterLayout(candidateSource) : nil;
    if (candidateSource && !sealedRasterLayout) candidateSource = nil;
    CjguiPreparedTextNodeLayout *painterLayout = sealedRasterLayout ?: sharedLayout;
    BOOL sourceMatchesRetainedTiles = CjguiTextRasterPixelsEqual(
        node.textTextureSourceCredential, candidateSource);
    for (NSValue *rectValue in tiles) {
        @autoreleasepool {
            id<MTLTexture> retained = sourceMatchesRetainedTiles
                ? CjguiComposableRetainedTextTile(node, key, rectValue.rectValue, scaleX) : nil;
            if (retained) {
                uint64_t retainedBytes = (uint64_t)retained.width * (uint64_t)retained.height * 4u;
                [prepared addObject:retained];
                actualBytes += retainedBytes;
                continue;
            }
            uint64_t tileBytes = 0;
            id<MTLTexture> texture = CjguiRasterComposableTextTexture(metalView, node, scaleX, scaleY, displayText,
                                                               rectValue.rectValue, &tileBytes,
                                                               painterLayout
#ifdef CJGUI_INTERNAL_TESTING
                                                               , reason
#endif
                                                               , NULL, 0);
            if (!texture || tileBytes == 0) {
                CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE(
                    texture ? "text_texture.tile_raster_zero_bytes" : "text_texture.tile_raster_nil",
                    texture ? tileBytes : 0, 1);
                return nil;
            }
            [prepared addObject:texture];
            actualBytes += tileBytes;
        }
    }
    if (actualBytes != plannedBytes) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.actual_planned_mismatch",
            actualBytes, plannedBytes);
        return nil;
    }
    node.textTexture = prepared.count == 1 ? prepared.firstObject : nil;
    node.textTileTextures = prepared.count > 1 ? [prepared copy] : nil;
    node.textTileRects = prepared.count > 1 ? tiles : nil;
    node.textTextureByteCount = actualBytes; node.textTextureCacheKey = key;
    node.textTextureRect = prepared.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    node.preparedTextLayout = sharedLayout;
    // The credential becomes the texture's provenance only after every tile
    // has completed rasterization and upload.
    node.textTextureSourceCredential = candidateSource;
    node.textVisibilityRasterLayout = (CjguiKeepMultilineSourcePaintLayout(candidateCtx, node) ||
        CjguiObserveAllTextSurfaceFrames()) ? sealedRasterLayout : nil;
    node.readonlyTextPaintFacts = painterLayout
        ? painterLayout.readonlyTextPaintFacts : (CjguiReadonlyTextPaintFacts){0};
    id<MTLTexture> firstPreparedTexture = prepared.firstObject;
    if (!firstPreparedTexture) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.prepared_array_empty", prepared.count, 1);
        return nil;
    }
#undef CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE
    return firstPreparedTexture;
}

// An owner acknowledgement for the still-focused, same-identity input is not
// a new visual candidate.  The Cangjie bridge deliberately omits its value so
// setNodesFromProjection can retain the already accepted NSTextView value;
// replacing the retained active texture here would rasterize and upload that
// exact text/caret state again immediately afterwards.  Keep the existing
// scene-owned resource through this narrow hand-off. Any identity, kind,
// style, scale, tile, external-value, or retry difference still reaches
// refreshGpuTextForActiveInput and gets its normal body-cache-key check;
// selection, marked ranges and the caret are direct scene geometry.
static BOOL CjguiComposableTextResourceAcknowledgesActiveLocalInput(
    CJGuiInternalComposableSceneNode *node, CJGuiInternalComposableSceneNode *live) {
    if (!node || !live || node.node.preservesActiveLocalText == 0) return NO;
    // `preservesActiveLocalText` is the one-shot transport hint, while an
    // empty staged value is its concrete Cangjie-to-NSString hand-off form.
    // A non-empty value remains a visual candidate (including geometry or
    // tile changes in native scene probes) and must prepare normally.
    if (node.value.length != 0) return NO;
    uint32_t kind = node.node.nodeKind;
    if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return NO;
    return node.node.nodeId == live.node.nodeId &&
        node.node.resourceId == live.node.resourceId && kind == live.node.nodeKind;
}

static void CjguiTraceSingleLinePlacement(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, unsigned phase);

// Clears ONE node's derived text resource fields. Semantic content (value,
// label, geometry, identity) is untouched, so the node can be re-prepared
// verbatim. ARC releases only this holder's strong references; a texture
// object shared with another node stays alive through that other holder.
static void CjguiReleaseComposableTextResource(CJGuiInternalComposableSceneNode *node) {
    if (!node) return;
    node.textTexture = nil;
    node.textTileTextures = nil;
    node.textTileRects = nil;
    node.textTextureCacheKey = @"";
    node.textTextureSourceCredential = nil; node.textVisibilityRasterLayout = nil;
    node.readonlyTextPaintFacts = (CjguiReadonlyTextPaintFacts){0};
    node.textTextureByteCount = 0;
    node.textTextureRect = NSZeroRect;
}

// The unchanged-slot fast path does no scene search. Only a changed static
// identity searches the bounded accepted scene; no global cache or input proxy
// migration is introduced. Slot aliasing remains a separate COW decision.
static CJGuiInternalComposableSceneNode *CjguiCandidateWithStaticTextSource(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *candidate, const CjguiInternalRendererComposableNode *raw,
    uint32_t index, uint64_t version) {
    if (!CjguiComposableHasImmutableTextPixels(raw->nodeKind) ||
        (candidate.node.nodeId == raw->nodeId && candidate.node.resourceId == raw->resourceId &&
         candidate.node.nodeKind == raw->nodeKind)) return candidate;
    for (CJGuiInternalComposableSceneNode *source in ctx.composableNodes) {
        if (source.node.nodeId == raw->nodeId && source.node.resourceId == raw->resourceId &&
            source.node.nodeKind == raw->nodeKind)
            return CjguiCloneComposableSceneNode(ctx, source, index, version);
    }
    CJGuiInternalComposableSceneNode *slot = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
    if (candidate == slot) candidate = CjguiCloneComposableSceneNode(ctx, slot, index, version);
    if (candidate) {
        CjguiReleaseComposableTextResource(candidate);
        candidate.preparedTextLayout = nil;
        candidate.textMeasureValid = NO;
    }
    return candidate;
}

// A rejected scene transaction must not keep candidate-unique derived text
// resources alive until the next configure or close. Only staged entries that
// are NOT the committed node at the same index are cleared: a COW-shared
// entry IS the accepted scene's own holder and is never touched. Clearing
// derived fields only (never semantic content) keeps even a direct same-
// candidate retry correct, because empty derived state is simply re-prepared.
// When a staged clone still shares the accepted texture object, the committed
// node's own strong reference keeps that texture alive; this helper releases
// the candidate's hold, never the accepted scene's.
static void CjguiReleaseFailedCandidateTextResources(CJGuiInternalSession *ctx) {
    if (!ctx) return;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        if (!node || node == live) continue;
        CjguiReleaseComposableTextResource(node);
    }
}

// Defined after the overlay @interface (it reads the active-input identity
// properties); declared here because the prepare pass runs earlier in file.
static BOOL CjguiStagedNodeIsFocusedInput(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node);
static BOOL CjguiStagedFocusedMultilineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale);
static CjguiInternalRendererStatus CjguiPrepareStagedFocusedMultilineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes);
static BOOL CjguiStagedFocusedSingleLineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale);
static CjguiInternalRendererStatus CjguiPrepareStagedFocusedSingleLineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes);

// Defined later in the file but needed by the prepare pass, which converts a
// node-local declared caret into the view-space rect decorations are stored in.
static NSRect CjguiComposableRect(CJGuiInternalComposableSceneNode *node, NSView *view);

static NSArray<id<MTLTexture>> *CjguiComposableTextTexturesInNodes(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    NSMutableArray<id<MTLTexture>> *textures = [NSMutableArray array];
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.textTexture) [textures addObject:node.textTexture];
        for (id<MTLTexture> texture in node.textTileTextures)
            if (texture) [textures addObject:texture];
    }
    return [textures copy];
}

// Count physical texture generations exactly once across the accepted scene
// and all GPU submissions. An old generation can outlive its scene node; a
// shared tile or cache hit must not be charged twice. Candidate fresh bytes
// are added by the caller before any allocation.
static uint64_t CjguiComposableRetainedTextTextureBytes(CJGuiInternalSession *ctx) {
    NSHashTable<id<MTLTexture>> *unique = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(ctx.composableNodes))
        [unique addObject:texture];
    [ctx.submittedTextLedger addUnfinishedTexturesTo:unique];
    NSMutableArray<CjguiComposablePreparation *> *preparations =
        [ctx.retiringComposablePreparations mutableCopy] ?: [NSMutableArray array];
    if (ctx.composablePreparation) [preparations addObject:ctx.composablePreparation];
    for (CjguiComposablePreparation *preparation in preparations) {
        for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(preparation.nodes))
            [unique addObject:texture];
        for (id<MTLTexture> texture in preparation.textures) [unique addObject:texture];
    }
    NSMutableArray<CjguiSourceProxyPreparation *> *sourcePreparations =
        [ctx.retiringSourceProxyPreparations mutableCopy] ?: [NSMutableArray array];
    if (ctx.sourceProxyPreparation) [sourcePreparations addObject:ctx.sourceProxyPreparation];
    for (CjguiSourceProxyPreparation *preparation in sourcePreparations) {
        if (preparation.target)
            for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(@[preparation.target]))
                [unique addObject:texture];
        for (id<MTLTexture> texture in preparation.textures) [unique addObject:texture];
    }
    return CjguiCountRetainedTextTextureBytes(unique);
}

// Defined after the concrete overlay interface. These are read-only source
// proofs; unlike focused staging helpers they never configure a live proxy.
static BOOL CjguiPreparationNativeSourceMatches(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *preparation);
static const char *CjguiPreparationActiveNodeReuseRefusal(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, NSString *desiredRuns, CGFloat scale);

static CjguiInternalRendererStatus CjguiPreparationUnsupported(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *p,CJGuiInternalComposableSceneNode *node,const char *reason) {
    // Optional, bounded attribution at the actual refusing branch. No body or
    // business value is logged, and the default path adds no sample storage.
    if(getenv("CJGUI_PREPARATION_UNSUPPORTED_TRACE") && ctx.preparationFallbackTraceCount<32) {
        fprintf(stderr,"CJGUI_PREPARATION_UNSUPPORTED sample=%u mono_ns=%llu session=%llu generation=%llu preparation=%llu scene=%llu node=%llu kind=%u phase=%u reason=%s\n",
            ++ctx.preparationFallbackTraceCount,(unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
            (unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,
            (unsigned long long)p.preparationId,(unsigned long long)p.projectionVersion,
            (unsigned long long)node.node.nodeId,node.node.nodeKind,(unsigned)p.phase,reason);
    }
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

static void CjguiResetPreparationNodeCursor(CjguiComposablePreparation *p) {
    p.phase = 0; p.tileCursor = 0; p.text = nil; p.key = nil; p.tiles = nil;
    p.textures = nil; p.sourceLayout = nil; p.painter = nil; p.sourceCredential = nil;
    p.plannedBytes = 0; p.producedBytes = 0;
}

static BOOL CjguiRetireComposablePreparationUnit(CJGuiInternalSession *ctx) {
    CjguiComposablePreparation *p = ctx.retiringComposablePreparations.firstObject;
    if (!p) return NO;
    if (p.textWork.job || p.textWork.waitingTicket) {
        CjguiCancelTextPreparationWorker(p);
        if (p.textWork.job) {
            if (CjguiTextWorkIsLive(p.textWork.job)) return NO;
            CjguiTextWorkFinish(p.textWork, NO);
        }
    }
    if (p.textures.count) { [p.textures removeLastObject]; return YES; }
    // Release at most one bounded node/layout graph per unit, including its
    // textures. An accepted/GPU-shared resource retains its independent hold.
    if (p.nodes.count) { [p.nodes removeLastObject]; return YES; }
    CjguiResetPreparationNodeCursor(p);
    [ctx.retiringComposablePreparations removeObjectAtIndex:0];
    return YES;
}

// Reclamation owns a bounded allowance as well as the unchanged two-graph
// quota. A live worker yields immediately; retirement is never busy-waited.
static BOOL CjguiDrainComposableRetirement(CJGuiInternalSession *ctx, uint64_t ownerDeadline) {
    uint64_t now = cjgui_internal_renderer_owner_clock_ns();
    uint64_t limit = now + 1000000ull;
    if (ownerDeadline && ownerDeadline < limit) limit = ownerDeadline;
    for (NSUInteger unit = 0; unit < 256 && ctx.retiringComposablePreparations.count; ++unit) {
        if (cjgui_internal_renderer_owner_clock_ns() >= limit ||
            !CjguiRetireComposablePreparationUnit(ctx)) break;
    }
    return ctx.retiringComposablePreparations.count < 2;
}

// Reading viewport belongs to the overlay's retained identity map. Staged
// candidate preparation must stamp it before computing a static multiline
// texture key or raster source, so the declared value and pixels agree.
@protocol CjguiReadingViewportLookup <NSObject>
- (CGFloat)multilineScrollOffsetForNode:(CJGuiInternalComposableSceneNode *)node;
@end

static CGFloat CjguiStagedReadingScrollForNode(CJGuiInternalSession *ctx,
                                               CJGuiInternalComposableSceneNode *node) {
    id<CjguiReadingViewportLookup> overlay = (id<CjguiReadingViewportLookup>)ctx.composableSceneOverlay;
    return overlay ? [overlay multilineScrollOffsetForNode:node] : 0.0;
}
