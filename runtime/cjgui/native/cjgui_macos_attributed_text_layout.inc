static NSAttributedString *CjguiComposableAttributedText(CJGuiInternalComposableSceneNode *node,
    NSString *displayText, NSDictionary *baseAttributes, const CjguiInternalTextStyleRun *runs,
    uint32_t runCount);
static NSData *CjguiComposableRasterStyleRunData(CJGuiInternalComposableSceneNode *node,
                                                  NSData *decoded) {
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        decoded.length < sizeof(CjguiInternalTextStyleRun)) return decoded;
    const CjguiInternalTextStyleRun *runs = decoded.bytes;
    NSUInteger count = decoded.length / sizeof(CjguiInternalTextStyleRun);
    NSMutableData *raster = [NSMutableData dataWithCapacity:decoded.length];
    for (NSUInteger index = 0; index < count; index++) {
        if (!runs[index].selectionBackground) [raster appendBytes:&runs[index] length:sizeof(runs[index])];
    }
    return raster;
}
static BOOL CjguiComposableRunsChangeMetrics(CJGuiInternalComposableSceneNode *node){
    if(!node.styleRunsSignature.length)return NO;
    NSData *data=CjguiComposableDecodeStyleRuns(node.styleRunsSignature);
    const CjguiInternalTextStyleRun *runs=data.bytes;
    for(NSUInteger i=0;i<data.length/sizeof(*runs);i++){
        if(!runs[i].selectionBackground && (runs[i].fontSize!=node.node.fontSize ||
            runs[i].fontWeight!=node.node.fontWeight || runs[i].fontFamily!=node.node.fontFamily))return YES;
    }
    return NO;
}
static CjguiPreparedTextNodeLayout *CjguiBuildPreparedAttributedLayout(
    CJGuiInternalComposableSceneNode *node, NSAttributedString *frozenText, NSFont *baseFont,
    CJGuiInternalSession *diagnosticSession, uint64_t positionLease) {
    BOOL timing = diagnosticSession && diagnosticSession.diagnosticTimingEnabled;
    uint64_t timingStarted = timing ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    NSRect textRect = CjguiComposableContentTextRect(node);
    return CjguiTextLayoutCreateForNode(node.node, textRect, frozenText, baseFont, diagnosticSession,
        positionLease, diagnosticSession ? ^{
            diagnosticSession.positionPrepareCount = CjguiSaturatingAddU64(
                diagnosticSession.positionPrepareCount, 1);
            if (timing) diagnosticSession.positionPrepareNanoseconds = CjguiSaturatingAddU64(
                diagnosticSession.positionPrepareNanoseconds,
                CjguiDiagnosticMonotonicNanoseconds() - timingStarted);
        } : (void (^)(void))nil);
}

static NSAttributedString *CjguiFreezeTextAttributes(CJGuiInternalComposableSceneNode *node,
    NSString *displayText, NSData *styleRunData, NSFont **resolvedFont) {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = CjguiComposableContentTextAlignment(node);
    paragraph.lineBreakMode = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
        ? NSLineBreakByWordWrapping : (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
            ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
    paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
    // Glyph textures are rasterized with an OPAQUE colour and the node's text
    // alpha is re-applied as a per-draw multiplier (CjguiEncodeMetalTexture).
    // This keeps the cached texture and the prepared layout valid across an
    // opacity animation instead of rebuilding TextKit and re-rasterizing every
    // frame; a static colour change still invalidates through the texture key.
    NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                               blue:node.node.textBlue alpha:1.0];
    NSFont *baseFont = CjguiComposableFont(node);
    NSMutableDictionary *attributes = [@{ NSFontAttributeName: baseFont,
                                  NSForegroundColorAttributeName: textColor,
                                  NSParagraphStyleAttributeName: paragraph } mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    if (node.node.textOverflow == 1) attributes[CjguiDeclaredPaintFontAttribute] = baseFont;
    // B4(2026-09-26): the shared prepared layout must carry the node's style
// runs. Since B2 made EVERY text node draw through this prepared TextKit
// stack, run-based paint (selection background, caret tint, inline code)
// was silently dropped here while the non-prepared path still applied it.
// Apply the SAME decoded runs the drawWithRect path uses.
    NSAttributedString *preparedAttributed = nil;
    if (getenv("PHAROS_TRACE_RUNS")) {
        fprintf(stderr, "PHAROS_PREP_RUNS node=%llu rawDataLen=%lu\n",
                (unsigned long long)node.node.nodeId,
                (unsigned long)styleRunData.length);
    }
    styleRunData = CjguiComposableRasterStyleRunData(node, styleRunData);
    if (styleRunData.length >= (NSUInteger)sizeof(CjguiInternalTextStyleRun)) {
        preparedAttributed = CjguiComposableAttributedText(node, displayText ?: @"", attributes,
            (const CjguiInternalTextStyleRun *)styleRunData.bytes,
            (uint32_t)(styleRunData.length / sizeof(CjguiInternalTextStyleRun)));
    }
    if (!preparedAttributed) preparedAttributed=[[NSAttributedString alloc] initWithString:displayText ?: @"" attributes:attributes];
    if (resolvedFont) *resolvedFont=baseFont;
    return preparedAttributed;
}

// The node's family codes identify immutable font generations. This key excludes
// paint, clipping and translation; width, paragraph and font facts remain exact.
static NSString *CjguiReadonlyMetricSignature(CJGuiInternalComposableSceneNode *node,NSString *body,CGFloat scale){
    if(node.node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || node.node.isInteractive) return nil;
    NSMutableString *key=[NSMutableString stringWithFormat:@"%@|%lld:%lld|%.17g:%u:%u|%.17g:%.17g|%u:%u|%.17g|%@",
        body,(long long)node.node.width,(long long)node.node.height,node.node.fontSize,node.node.fontWeight,node.node.fontFamily,
        node.node.letterSpacing,node.node.lineHeightPoints,node.node.textMaxLines,node.node.textOverflow,scale,NSApp.effectiveAppearance.name?:@""];
    NSData *data=CjguiComposableDecodeStyleRuns(node.styleRunsSignature);
    const CjguiInternalTextStyleRun *runs=data.bytes;
    for(NSUInteger i=0;i<data.length/sizeof(*runs);i++){
        if(runs[i].selectionBackground)continue;
        [key appendFormat:@"|%lld:%lld:%.17g:%u:%u",(long long)runs[i].start,(long long)runs[i].end,
            runs[i].fontSize,runs[i].fontWeight,runs[i].fontFamily];
    }
    return key;
}
static CjguiPreparedTextNodeLayout *CjguiReusableReadonlyGeometry(
    CJGuiInternalComposableSceneNode *node,NSString *text,CGFloat scale){
    CjguiPreparedTextNodeLayout *old=node.preparedTextLayout;
    NSString *key=CjguiReadonlyMetricSignature(node,text,scale);
    if(!old || !key || ![key isEqualToString:old.metricSignature])return nil;
    return old;
}
static CjguiPreparedTextNodeLayout *CjguiReadonlyPaintLayout(
    CJGuiInternalComposableSceneNode *node,CjguiPreparedTextNodeLayout *geometry,NSString *text){
    if(!geometry)return nil;
    NSFont *font=nil;
    NSAttributedString *paint=CjguiFreezeTextAttributes(node,text,CjguiComposableDecodeStyleRuns(node.styleRunsSignature),&font);
    return paint ? CjguiPaintLayout(geometry,paint) : nil;
}
static CjguiPreparedTextNodeLayout *CjguiReusableReadonlyLayout(
    CJGuiInternalComposableSceneNode *node,NSString *text,CGFloat scale){
    CjguiPreparedTextNodeLayout *geometry=CjguiReusableReadonlyGeometry(node,text,scale);
    return CjguiReadonlyPaintLayout(node,geometry,text);
}
static CjguiTextRasterSourceCredential *CjguiReadonlyRasterCredential(CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *layout,NSString *text,CGFloat scale,NSRect coverage,NSArray *tiles){
    // The retained reading viewport is part of the raster source. An unfocused
    // editor must paint the lines the focused view last presented, not the
    // document head, so the sealed static layout carries the native scroll.
    CGFloat scroll = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        isfinite(node.multilineTextureScroll) ? MAX(0.0, node.multilineTextureScroll) : 0.0;
    CjguiTextRasterSourceCredential *source=CjguiCreateTextRasterSourceCredential(node,layout.storage,layout.layoutManager,
        layout.container,nil,text,scale,coverage,tiles,NSMakePoint(node.node.x,node.node.y),scroll,0,0);
    if(!source || !layout.metricSignature)return source;
    if(layout.paintOverlay){
        NSAttributedString *frozen=nil;
        NSTextStorage *snapshot=[[NSTextStorage alloc] initWithAttributedString:layout.paintOverlay];
        NSArray *runs=CjguiFreezeRasterAttributeRuns(snapshot,&frozen);
        if(!runs || !frozen)return nil;
        source=[[CjguiTextRasterSourceCredential alloc] initWithBody:source.body attributeRuns:runs frozenAttributedBody:frozen
            temporaryAttributeRuns:source.temporaryAttributeRuns layoutDescription:source.layoutDescription tiles:source.tiles
            coverage:source.coverage origin:source.origin scale:source.scale bodyGeneration:source.bodyGeneration
            attributedGeneration:source.attributedGeneration];
    }
    source.readonlyGeometry=layout;
    return source;
}
static CjguiPreparedTextNodeLayout *CjguiPrepareTextNodeLayout(
    CJGuiInternalComposableSceneNode *node, NSString *displayText, CGFloat scaleX,
    NSData *styleRunData, CJGuiInternalSession *diagnosticSession) {
    NSFont *baseFont=nil;
    NSAttributedString *attributes=CjguiFreezeTextAttributes(node,displayText,styleRunData,&baseFont);
    CjguiPreparedTextNodeLayout *p=CjguiBuildPreparedAttributedLayout(node,attributes,baseFont,diagnosticSession,
        CjguiNextPreparedTextPositionLease());
    CjguiTextLayoutRecordMetricSignature(p, CjguiReadonlyMetricSignature(node,displayText,scaleX));
    return p;
}

static BOOL CjguiObserveAllTextSurfaceFrames(void) {
    const char *value = getenv("CJGUI_TEXT_SURFACE_TRACE_ALL_FRAMES");
    if (value && strcmp(value, "1") == 0) return YES;
    // The owned acceptance gesture enables paired range/layout facts before
    // its first layout and removes this marker at its terminal boundary.
    // No file contents or commands are read; the ordinary path stays off.
    const char *scope = getenv("CJGUI_TEXT_SURFACE_TRACE_SCOPE_FILE");
    return scope && scope[0] == '/' && access(scope, F_OK) == 0;
}

static BOOL CjguiKeepMultilineSourcePaintLayout(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    return ctx && ctx.ownedTextSessionBindingEpoch && ctx.ownedTextSessionNodeId == node.node.nodeId &&
        ctx.ownedTextSessionResourceId == node.node.resourceId &&
        ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

// The wire run type comes from the private paired source header.
// CjguiPrepareTextNodeLayout, which takes sizeof of the complete struct; a
// forward declaration alone left it incomplete at the use site.

static NSAttributedString *CjguiComposableAttributedText(CJGuiInternalComposableSceneNode *node,
                                                         NSString *displayText,
                                                         NSDictionary *baseAttributes,
                                                         const CjguiInternalTextStyleRun *runs,
                                                         uint32_t runCount) {
    NSMutableDictionary *typographicBase = [baseAttributes mutableCopy];
    CjguiApplyComposableTypography(typographicBase, node.node.letterSpacing, node.node.lineHeightPoints);
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc]
        initWithString:displayText attributes:typographicBase];
    if (!attributed || runCount == 0 || !runs) return attributed;
    NSUInteger length = attributed.length;
    const char *utf8 = displayText.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : 0;
    for (uint32_t i = 0; i < runCount; i++) {
        const CjguiInternalTextStyleRun *run = &runs[i];
        NSUInteger start = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->start), length);
        NSUInteger end = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->end), length);
        if (end <= start) continue;
        NSRange range = NSMakeRange(start, end - start);
        if (run->selectionBackground) {
            // Admission has already proved the exact scalar boundaries and
            // color. This branch precedes every font, foreground, paragraph,
            // and obliqueness write; none of the placeholders has authority.
            NSColor *background = CjguiSelectionBackgroundColorForRun(run);
            [attributed addAttribute:NSBackgroundColorAttributeName value:background range:range];
            continue;
        }
        // Runs may replace fonts/paint, never the node's paragraph facts.
        // This preserves fixed line height and the same wrap strategy used
        // by the prepared layout and the active text proxy.
        NSParagraphStyle *paragraph = typographicBase[NSParagraphStyleAttributeName];
        NSFont *font = CjguiComposableFontForStyle(run->fontSize, run->fontWeight, run->fontFamily);
        NSColor *color = [NSColor colorWithSRGBRed:run->red green:run->green blue:run->blue alpha:run->alpha];
        NSFont *effectiveFont = font ?: [NSFont systemFontOfSize:13.0];
        [attributed addAttribute:NSFontAttributeName value:effectiveFont range:range];
        if (baseAttributes[CjguiDeclaredPaintFontAttribute])
            [attributed addAttribute:CjguiDeclaredPaintFontAttribute value:effectiveFont range:range];
        [attributed addAttribute:NSForegroundColorAttributeName value:color range:range];
        [attributed addAttribute:NSParagraphStyleAttributeName value:paragraph range:range];
        if (run->strikethrough) {
            [attributed addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
        } else {
            [attributed removeAttribute:NSStrikethroughStyleAttributeName range:range];
        }
        if (run->fontFamily == 2 || run->fontFamily == 3) {
            // Synthetic oblique. Asking NSFontManager for an italic face returns
            // the upright system font for San Francisco, so emphasis had no
            // visible slant; NSObliqueness always produces one.
            [attributed addAttribute:NSObliquenessAttributeName value:@0.20 range:range];
        }
        if (run->hasBackground) {
            NSColor *background = [NSColor colorWithSRGBRed:run->backgroundRed
                                                       green:run->backgroundGreen
                                                        blue:run->backgroundBlue
                                                       alpha:run->backgroundAlpha];
            if (background) {
                [attributed addAttribute:NSBackgroundColorAttributeName value:background range:range];
            }
        }
    }
    return attributed;
}
