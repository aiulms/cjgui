static BOOL CjguiEncodeMetalVectorShape(id<MTLRenderCommandEncoder> encoder,
                                        CGFloat pointWidth, CGFloat pointHeight,
                                        CJGuiInternalMetalView *metalView,
                                        CJGuiInternalComposableSceneNode *node) {
    if (!encoder || !metalView || !node || !node.hasVectorGeometry || pointWidth <= 0.0 || pointHeight <= 0.0) return NO;
    CjguiInternalComposableVectorGeometry geometry = node.vectorGeometry;
    if (geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0) return NO;
    if (geometry.fillAlpha <= 0.0 && geometry.strokeAlpha <= 0.0) return YES;
    if (!CjguiEnsureComposableVectorPipeline(metalView)) return NO;
    CJGuiInternalVectorAsset *asset = CjguiResidentVectorAssetForNode(metalView, node);
    if (!asset.vertexBuffer || asset.vertexCount == 0) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    CJGuiInternalMetalVectorUniform uniform = {0};
    NSRect visualRect = CjguiComposableVisualNodeRect(node);
    uniform.nodeRect = (vector_float4){ (float)NSMinX(visualRect), (float)NSMinY(visualRect),
                                        (float)value.width, (float)value.height };
    uniform.viewBoxAndPointExtent = (vector_float4){ (float)geometry.viewBoxWidth, (float)geometry.viewBoxHeight,
                                                      (float)pointWidth, (float)pointHeight };
    CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
    uniform.rotation = (vector_float4){ (float)rotation.centerX, (float)rotation.centerY,
                                        (float)rotation.cosValue, (float)rotation.sinValue };
    uniform.scale = (vector_float4){ (float)rotation.scaleX, (float)rotation.scaleY, 0.0f, 0.0f };
    CjguiPopulateMetalVisualClipChain(uniform.clips, &uniform.clipRadii, &uniform.clipCount, node);
    uniform.fill = (vector_float4){ (float)geometry.fillRed, (float)geometry.fillGreen,
                                    (float)geometry.fillBlue, (float)geometry.fillAlpha };
    uniform.stroke = (vector_float4){ (float)geometry.strokeRed, (float)geometry.strokeGreen,
                                      (float)geometry.strokeBlue, (float)geometry.strokeAlpha };
    id<MTLRenderPipelineState> pipeline = metalView.composableUsesMultisampling
        ? metalView.composableMultisampleVectorPipeline : metalView.composableVectorPipeline;
    if (!pipeline) return NO;
    [encoder setRenderPipelineState:pipeline];
    [encoder setVertexBuffer:asset.vertexBuffer offset:0 atIndex:0];
    [encoder setVertexBytes:&uniform length:sizeof(uniform) atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:asset.vertexCount];
#ifdef CJGUI_INTERNAL_TESTING
    if (metalView.testComposableVectorDrawCount < UINT32_MAX)
        metalView.testComposableVectorDrawCount += 1;
#endif
    return YES;
}

static void CjguiEncodeMetalTexture(id<MTLRenderCommandEncoder> encoder, CGFloat pointWidth, CGFloat pointHeight,
                                    CGFloat x, CGFloat y, CGFloat width, CGFloat height, id<MTLTexture> texture,
                                    CJGuiInternalComposableSceneNode *node, BOOL appKitBitmapRows,
                                    float paintAlpha) {
    if (!texture || width <= 0.0 || height <= 0.0) return;
    CjguiInternalRendererComposableNode value = node.node;
    CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
    NSRect visual = CjguiComposableVisualNodeRect(node);
    x += (CGFloat)node.geometry.translateX;
    y += (CGFloat)node.geometry.translateY;
    float left = -1.0f + (float)(2.0 * x / pointWidth);
    float right = -1.0f + (float)(2.0 * (x + width) / pointWidth);
    float top = 1.0f - (float)(2.0 * y / pointHeight);
    float bottom = 1.0f - (float)(2.0 * (y + height) / pointHeight);
    CJGuiInternalMetalTextureVertex vertices[6] = {0};
    vector_float2 positions[6] = { { left, top }, { right, top }, { left, bottom }, { right, top }, { right, bottom }, { left, bottom } };
    // CGBitmapContext's first byte row is the opposite vertical origin from
    // the normalized rows consumed by this Metal texture sampler. AppKit text
    // is rasterized into that raw BGRA memory, while decoded image resources
    // already use Metal's expected row orientation. Keep the distinction at
    // the sole texture-encoding boundary so neither TextKit nor image loading
    // gains a second coordinate model.
    float textureTop = appKitBitmapRows ? 1.0f : 0.0f;
    float textureBottom = appKitBitmapRows ? 0.0f : 1.0f;
    vector_float2 texCoords[6] = { { 0, textureTop }, { 1, textureTop }, { 0, textureBottom },
                                   { 1, textureTop }, { 1, textureBottom }, { 0, textureBottom } };
    vector_float2 scenePoints[6] = { { (float)x, (float)y }, { (float)(x + width), (float)y }, { (float)x, (float)(y + height) }, { (float)(x + width), (float)y }, { (float)(x + width), (float)(y + height) }, { (float)x, (float)(y + height) } };
    // alpha == 0 is the ABI's "no tint" sentinel. The gate also keeps text
    // glyph textures (opaque rasterized colour) and shape fills out of the
    // multiply, so only image content can ever be recoloured.
    vector_float4 tint = (vector_float4){ 1.0f, 1.0f, 1.0f, 1.0f };
    if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && value.iconTintAlpha > 0.0) {
        tint = (vector_float4){ (float)value.iconTintRed, (float)value.iconTintGreen,
                                (float)value.iconTintBlue, (float)value.iconTintAlpha };
    }
    for (uint32_t i = 0; i < 6; i++) {
        if (rotation.active) {
            CGFloat rotatedX = 0.0, rotatedY = 0.0;
            CjguiRotateMetalPoint(&rotation, scenePoints[i].x, scenePoints[i].y, &rotatedX, &rotatedY);
            vertices[i].position = (vector_float2){ -1.0f + (float)(2.0 * rotatedX / pointWidth),
                1.0f - (float)(2.0 * rotatedY / pointHeight) };
            vertices[i].scenePoint = (vector_float2){ (float)rotatedX, (float)rotatedY };
        } else {
            vertices[i].position = positions[i]; vertices[i].scenePoint = scenePoints[i];
        }
        vertices[i].texCoord = texCoords[i];
        vertices[i].localPoint = (vector_float2){
            (float)((scenePoints[i].x - (float)NSMinX(visual)) * rotation.scaleX),
            (float)((scenePoints[i].y - (float)NSMinY(visual)) * rotation.scaleY) };
        CjguiPopulateMetalVisualClipChain(vertices[i].clips, &vertices[i].clipRadii, &vertices[i].clipCount, node);
        CGFloat scaledWidth = (CGFloat)value.width * rotation.scaleX;
        CGFloat scaledHeight = (CGFloat)value.height * rotation.scaleY;
        vertices[i].nodeRect = (vector_float4){ (float)NSMinX(visual), (float)NSMinY(visual),
                                                (float)scaledWidth, (float)scaledHeight };
        vertices[i].nodeCornerRadius = (float)MIN(MAX(0.0, (CGFloat)value.cornerRadius * MIN(rotation.scaleX, rotation.scaleY)),
                                                 MIN(scaledWidth, scaledHeight) / 2.0);
        vertices[i].paintAlpha = paintAlpha;
        vertices[i].tint = tint;
    }
    [encoder setVertexBytes:vertices length:sizeof(vertices) atIndex:0];
    [encoder setFragmentTexture:texture atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
}

static NSString *CjguiComposableGpuTextValueWithActiveValue(CJGuiInternalComposableSceneNode *node,
                                                             NSString *activeValue) {
    if (!node) return @"";
    NSString *value = activeValue ?: node.value ?: @"";
    uint32_t kind = node.node.nodeKind;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return value;
    // A tab page title is a LABEL. Its value carries the page key that Cangjie
    // resolves the activation against, so painting "label value" would put a
    // machine key on screen next to the human title.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) return node.label ?: @"";
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *mark = [value isEqualToString:@"true"] ? @"☑" : @"☐";
        return node.label.length > 0 ? [NSString stringWithFormat:@"%@ %@", mark, node.label] : mark;
    }
    // Buttons carry their visible action in both projection fields: label is
    // the semantic name and value remains the ordinary display value.  Paint
    // it once when those fields agree, without changing either the accessible
    // label/value pair or distinct form-control label/value rendering.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON && node.label.length > 0 &&
        [node.label isEqualToString:value]) return value;
    return node.label.length > 0 ? [NSString stringWithFormat:@"%@ %@", node.label, value] : value;
}

static NSString *CjguiComposableGpuTextValue(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableGpuTextValueWithActiveValue(node, nil);
}

// The composable node kinds whose visible text is owned by the framework:
// admission, scene text-resource accounting, encoding, CPU-overlay exclusion and
// readback classification all ask THIS predicate. A tab page title belongs here
// with the buttons: it is an actionable control that carries a scoped identity
// and an accessible label, so leaving it out made the title reachable by
// pointer/AX/keyboard while never painting its own text.
//
// The active-TextKit paths (active-input refresh, decoration restore and
// focus-loss preparation) must NOT ask this predicate: those paths need a caret,
// selection and marked text, and a title has none. They ask
// `CjguiComposableNodeIsTextInput` instead, so a focused title cannot reach a
// focus-loss reraster that is charged outside the scene text-budget check.
static BOOL CjguiComposableNodeHasGpuText(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT;
}

// A plain text label and a tab page title draw their own single line inside the
// declared rect, so both use the tight label inset. Inputs and buttons keep the
// larger control-chrome inset. Measurement and both raster paths must agree.
static BOOL CjguiComposableNodeUsesLabelTextInset(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE;
}

// Buttons may opt into content alignment through the public style fact.
// Node alignX/alignY place the node; these values place its text only.
static BOOL CjguiComposableNodeAlignsContentVertically(CJGuiInternalComposableSceneNode *node) {
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        (node.node.contentAlignY == 2 || node.node.contentAlignY == 3);
}

static NSTextAlignment CjguiComposableContentTextAlignment(CJGuiInternalComposableSceneNode *node) {
    if (!node || node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON) return NSTextAlignmentLeft;
    if (node.node.contentAlignX == 2) return NSTextAlignmentCenter;
    if (node.node.contentAlignX == 3) return NSTextAlignmentRight;
    return NSTextAlignmentLeft;
}

static CGFloat CjguiComposableContentLineHeight(CJGuiInternalComposableSceneNode *node) {
    if (node.node.lineHeightPoints > 0.0) return (CGFloat)CjguiComposableLineHeight(node.node.lineHeightPoints);
    NSFont *font = CjguiComposableFont(node);
    return ceil([font ascender] - [font descender] + [font leading]);
}

// The ONE content rect consumed by prepared layout, the drawWithRect fallback
// and the raster credential. START keeps the whole inset; CENTER and END place
// a single-line button's line box inside it. END is the bottom of the content
// box in the flipped scene space.
static NSRect CjguiComposableContentTextRect(CJGuiInternalComposableSceneNode *node) {
    NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    NSUInteger lineLimit = node.node.textMaxLines ?: (node.node.textOverflow == 1 ? 1 : 0);
    if (CjguiComposableNodeAlignsContentVertically(node) && lineLimit <= 1) {
        CGFloat lineHeight = CjguiComposableContentLineHeight(node);
        if (lineHeight > 0.0 && lineHeight < textRect.size.height) {
            if (node.node.contentAlignY == 2) {
                textRect.origin.y += (textRect.size.height - lineHeight) / 2.0;
            } else {
                textRect.origin.y += textRect.size.height - lineHeight;
            }
            textRect.size.height = lineHeight;
        }
    }
    return textRect;
}

// The rect the empty-text layout preparation would use. An empty result is the
// named "no preparable geometry" state for a text node (zero-sized or thinner
// than the text inset): it is NOT a change, so the caller must not clone and
// retry next refresh.
static BOOL CjguiComposableEmptyTextLayoutRect(CJGuiInternalComposableSceneNode *node, NSRect *outRect) {
    if (!node) return NO;
    NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    if (outRect) *outRect = textRect;
    return !NSIsEmptyRect(textRect) && textRect.size.width > 0 && textRect.size.height > 0;
}

// A text texture is only a projection of the pixels that can reach the
// drawable in this scene.  Keep its logical rectangle in scene coordinates:
// the encoder can then place the tile without changing TextKit/NSString
// layout coordinates, while the allocation is bounded by the resolved clip.
static NSDictionary *CjguiComposableTypographyAttributesForNode(NSDictionary *base,
    CJGuiInternalComposableSceneNode *node) {
    NSMutableDictionary *attributes = [base mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    return attributes;
}

static BOOL CjguiComposableRunsChangeMetrics(CJGuiInternalComposableSceneNode *node);

static NSRect CjguiComposableTextTextureRectForNodeWithText(CJGuiInternalComposableSceneNode *node,
                                                             NSString *displayText) {
    if (!node) return NSZeroRect;
    CjguiInternalRendererComposableNode value = node.node;
    NSRect nodeRect = NSMakeRect((CGFloat)value.x, (CGFloat)value.y,
                                 MAX(0.0, (CGFloat)value.width), MAX(0.0, (CGFloat)value.height));
    NSRect clipRect = NSMakeRect((CGFloat)value.clipX, (CGFloat)value.clipY,
                                 MAX(0.0, (CGFloat)value.clipWidth), MAX(0.0, (CGFloat)value.clipHeight));
    // Extent measurement can only shrink this raw node rectangle. If the raw
    // translated bounds cannot reach the visual clip, skip the expensive
    // measurement and return the same empty GPU coverage immediately.
    NSRect visualClip = CjguiComposableVisualClipBounds(node);
    if (node.geometry.clipCount == 0) visualClip = clipRect;
    NSRect rawVisualBody = NSOffsetRect(nodeRect, (CGFloat)node.geometry.translateX,
                                       (CGFloat)node.geometry.translateY);
    if (NSIsEmptyRect(NSIntersectionRect(rawVisualBody, visualClip))) return NSZeroRect;
    if (value.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        value.textMaxLines == 0 && value.textOverflow == 0 && !CjguiComposableRunsChangeMetrics(node) &&
        NSWidth(nodeRect) > 14.0 && NSHeight(nodeRect) > 4.0) {
        NSString *text = displayText ?: CjguiComposableGpuTextValue(node);
        if (text.length == 0) return NSZeroRect;
        CGFloat insetY = CjguiComposableNodeUsesLabelTextInset(value.nodeKind) ? 2.0 : 6.0;
        NSRect drawRect = NSInsetRect(nodeRect, 7.0, insetY);
        BOOL sameMeasure = node.textMeasureValid &&
            node.textMeasuredWidth == NSWidth(drawRect) &&
            node.textMeasuredFontSize == value.fontSize &&
        node.textMeasuredLetterSpacing == value.letterSpacing &&
        node.textMeasuredLineHeight == value.lineHeightPoints &&
            node.textMeasuredFontWeight == value.fontWeight &&
            node.textMeasuredFontFamily == value.fontFamily &&
            node.textMeasuredNodeKind == value.nodeKind &&
            [node.textMeasuredSource isEqualToString:text];
        NSSize measuredExtent = node.textMeasuredExtent;
        if (!sameMeasure) {
            NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
            paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
            // Prose wraps by word on both pixel and extent paths. Ideographs
            // still break per character; translation never changes this rule.
            paragraph.lineBreakMode = value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
                ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
            NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{NSFontAttributeName: CjguiComposableFont(node),
                                         NSParagraphStyleAttributeName: paragraph}, node);
            NSRect measured = [text boundingRectWithSize:NSMakeSize(NSWidth(drawRect), CGFLOAT_MAX / 4.0)
                                                 options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                              attributes:attributes];
#ifdef CJGUI_INTERNAL_TESTING
            node.testTextExtentMeasurementCount += 1;
#endif
            measuredExtent = measured.size;
            // This memo is derived, never a text owner or GPU resource. A
            // failed candidate may leave it on a shared accepted node without
            // changing pixels, geometry, focus, or any accepted version.
            node.textMeasuredSource = text;
            node.textMeasuredWidth = NSWidth(drawRect);
            node.textMeasuredFontSize = value.fontSize;
    node.textMeasuredLetterSpacing = value.letterSpacing;
    node.textMeasuredLineHeight = value.lineHeightPoints;
            node.textMeasuredFontWeight = value.fontWeight;
            node.textMeasuredFontFamily = value.fontFamily;
            node.textMeasuredNodeKind = value.nodeKind;
            node.textMeasuredExtent = measuredExtent;
            node.textMeasureValid = YES;
        }
        // Glyph antialiasing and fallback font overhang need a small guard band.
        // The measurement uses precisely the same font, paragraph rule and
        // original draw width as the raster path; it never changes wrapping.
        CGFloat drawnWidth = MIN(NSWidth(drawRect), MAX(1.0, ceil(measuredExtent.width) + 2.0));
        CGFloat drawnHeight = MIN(NSHeight(drawRect), MAX(1.0, ceil(measuredExtent.height) + 2.0));
        nodeRect = NSIntersectionRect(nodeRect,
            NSMakeRect(NSMinX(drawRect) - 1.0, NSMinY(drawRect) - 1.0,
                       drawnWidth + 2.0, drawnHeight + 2.0));
    }
    // Coverage is a projection of the accepted visual clip into the node's
    // unchanged layout space. A moving clip owner and a moving node are
    // separate transforms; subtract only the node's cumulative translation.
    // Recompute after extent measurement has shrunk nodeRect so clips outside
    // the measured coverage cannot become a guard-only raster sliver.
    NSRect visualBody = NSOffsetRect(nodeRect, (CGFloat)node.geometry.translateX,
                                    (CGFloat)node.geometry.translateY);
    NSRect visible = NSIntersectionRect(visualBody, visualClip);
    if (NSIsEmptyRect(visible)) return NSZeroRect;
    NSRect layoutVisible = NSOffsetRect(visible, -(CGFloat)node.geometry.translateX,
                                       -(CGFloat)node.geometry.translateY);
    // Finite glyph/AA guard around the visible region. Tile selection snaps
    // this range to a stable node-local grid; the Metal clip stays exact.
    return NSIntersectionRect(nodeRect, NSInsetRect(layoutVisible, -2.0, -2.0));
}

static NSRect CjguiComposableTextTextureRectForNode(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableTextTextureRectForNodeWithText(node, nil);
}

// Coverage conservatively selects local glyph tiles. Rectangular and rounded
// ancestor clips are applied by the visual shader, never baked into glyph
// pixels; changing only that clip must not change the raster cache key.
static NSString *CjguiComposableTextClipSignature(CJGuiInternalComposableSceneNode *node) {
    (void)node;
    // Ancestor clips, including rounded corners, are applied by the visual
    // shader. No moving ancestor clip is baked into a body tile.
    return @"visual_shader_clip_tile_v2";
}

static NSString *CjguiComposableTextTextureKey(CJGuiInternalComposableSceneNode *node, CGFloat scaleX, CGFloat scaleY,
                                               NSString *displayText, NSRect textureRect) {
    if (!node) return @"";
    (void)textureRect;
    CjguiInternalRendererComposableNode value = node.node;
    // The node's dynamic text alpha is deliberately NOT part of the key: it is
    // applied as a per-draw multiplier on the cached glyph texture, so an
    // opacity animation never re-prepares TextKit or re-rasterizes. The static
    // colour channels DO participate, so a real colour change still invalidates.
    NSString *key = [NSString stringWithFormat:@"tile_v2:%u:%lld:%lld:%0.3f:%0.3f:%0.3f:%u:%u:%0.4f:%0.4f:%0.4f:%@:%@:%@",
            value.nodeKind, value.width, value.height,
            scaleX, scaleY, value.fontSize, value.fontWeight, value.fontFamily,
            value.textRed, value.textGreen, value.textBlue,
            displayText ?: @"", CjguiComposableTextClipSignature(node),
            value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
                ? CjguiComposableRasterStyleSignature(node.styleRunsSignature) : (node.styleRunsSignature ?: @"")];
    key = [key stringByAppendingFormat:@":overflow:%u:%u:content:%lld:%lld:typography:%.17g:%.17g:font:%.17g",
        value.textMaxLines, value.textOverflow, value.contentAlignX, value.contentAlignY,
        CjguiComposableLetterSpacing(value.letterSpacing), CjguiComposableLineHeight(value.lineHeightPoints), value.fontSize];
    if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        key = [key stringByAppendingFormat:@":mlscroll:%.3f", node.multilineTextureScroll];
    return key;
}

// Work in integer logical points so adjacent tiles share an exact edge at
// both supported display scales. The last tile may be smaller. Each returned
// rect is independently admitted by the old 8 MiB allocation check; the sum
// is charged to the 24 MiB accepted scene before any texture is created.
static NSRect CjguiComposableTextNodeLayoutRect(CJGuiInternalComposableSceneNode *node) {
    CjguiInternalRendererComposableNode value = node.node;
    return NSMakeRect((CGFloat)value.x, (CGFloat)value.y,
                      MAX(0.0, (CGFloat)value.width), MAX(0.0, (CGFloat)value.height));
}

static id<MTLTexture> CjguiComposableFindTextTileByLocalRect(CJGuiInternalComposableSceneNode *node,
    NSRect requested, CGFloat scale) {
    if (!node) return nil;
    NSRect localRequested = NSOffsetRect(requested, -(CGFloat)node.node.x, -(CGFloat)node.node.y);
    NSUInteger count = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    for (NSUInteger index = 0; index < count; index++) {
        NSRect oldRect = node.textTileRects.count > 0 ? node.textTileRects[index].rectValue : node.textTextureRect;
        if (!NSEqualRects(localRequested, NSOffsetRect(oldRect,
                -node.textTileLayoutOrigin.x, -node.textTileLayoutOrigin.y))) continue;
        id<MTLTexture> retained = node.textTileTextures.count > 0 ? node.textTileTextures[index] : node.textTexture;
        NSUInteger width = 0, height = 0, rowBytes = 0;
        uint64_t bytes = 0;
        if (retained && CjguiCheckedComposableTextTextureBytes(NSWidth(requested), NSHeight(requested),
                scale, scale, &width, &height, &rowBytes, &bytes) &&
            retained.width == width && retained.height == height) return retained;
    }
    return nil;
}

static id<MTLTexture> CjguiComposableRetainedTextTile(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSRect requested, CGFloat scale) {
    return [node.textTextureCacheKey isEqualToString:key]
        ? CjguiComposableFindTextTileByLocalRect(node, requested, scale) : nil;
}

static BOOL CjguiComposableTextTilesAlreadyCovered(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSArray<NSValue *> *tiles, CGFloat scale) {
    NSUInteger oldCount = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    if (oldCount != tiles.count || oldCount == 0) return NO;
    for (NSValue *tile in tiles)
        if (!CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale)) return NO;
    return YES;
}

// Coverage is compared in node-local coordinates. Reusing immutable pixels
// still requires adopting their current scene destinations; raster provenance
// and the texture objects remain exactly the original accepted source.
static void CjguiAdoptComposableTextTilePlacement(CJGuiInternalComposableSceneNode *node,
    NSArray<NSValue *> *tiles) {
    if (!node || tiles.count == 0) return;
    node.textTileRects = tiles.count > 1 ? tiles : nil;
    node.textTextureRect = tiles.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
}

static uint64_t CjguiComposableFreshTextTileBytes(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSArray<NSValue *> *tiles, CGFloat scale) {
    uint64_t missing = 0;
    for (NSValue *tile in tiles) {
        if (CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale)) continue;
        NSUInteger width = 0, height = 0, row = 0;
        uint64_t bytes = 0;
        if (!CjguiCheckedComposableTextTextureBytes(NSWidth(tile.rectValue), NSHeight(tile.rectValue),
            scale, scale, &width, &height, &row, &bytes) || UINT64_MAX - missing < bytes) return UINT64_MAX;
        missing += bytes;
    }
    return missing;
}
