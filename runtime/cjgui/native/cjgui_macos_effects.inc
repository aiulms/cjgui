// Effect cache accounting, subtree encoding, and backdrop passes.

static BOOL CjguiEffectFiniteUnit(double value) {
    return isfinite(value) && value >= 0.0 && value <= 1.0;
}

// No group span may cross a containing group's end. Relative subtree counts
// survive Cangjie layout COW replay without index relocation. Validate this
// before any text preparation or target allocation so malformed FFI values
// cannot publish a partially composited candidate.
static CjguiInternalRendererStatus CjguiValidateEffectGroupTopology(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    NSUInteger ends[CjguiEffectGroupDepthCapacity] = {0};
    uint32_t depth = 0, groupCount = 0, backdropCount = 0;
    for (NSUInteger index = 0; index < nodes.count; index++) {
        while (depth > 0 && index >= ends[depth - 1]) depth--;
        CjguiInternalRendererComposableNode value = nodes[index].node;
        if (value.effectGroupPresent == 0) continue;
        if (value.effectGroupPresent != 1 || ++groupCount > CjguiEffectGroupCapacity ||
            depth >= CjguiEffectGroupDepthCapacity || value.effectGroupSubtreeCount == 0 ||
            value.effectGroupSubtreeCount > nodes.count - index ||
            (depth > 0 && value.effectGroupSubtreeCount > ends[depth - 1] - index) ||
            !CjguiEffectFiniteUnit(value.effectGroupOpacity) || value.effectGroupBlendMode > 1 ||
            value.effectMaskPresent > 1 || value.effectBackdropBlurRadiusPoints > 16 ||
            value.effectBackdropBlurFallback != 0) return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
        // The first bounded backdrop slice has one root-level sampling group.
        // Nested/multiple backdrop readers need a separate dependency graph.
        if (value.effectBackdropBlurRadiusPoints > 0 && (depth > 0 || ++backdropCount > 1))
            return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
        if (value.effectMaskPresent) {
            if (value.effectMaskStopCount < 2 || value.effectMaskStopCount > 4 ||
                !CjguiEffectFiniteUnit(value.effectMaskStartX) ||
                !CjguiEffectFiniteUnit(value.effectMaskStartY) ||
                !CjguiEffectFiniteUnit(value.effectMaskEndX) ||
                !CjguiEffectFiniteUnit(value.effectMaskEndY))
                return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
            double dx = value.effectMaskEndX - value.effectMaskStartX;
            double dy = value.effectMaskEndY - value.effectMaskStartY;
            if (dx * dx + dy * dy <= 1.0e-12)
                return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
            double positions[4] = {value.effectMaskStop0Position, value.effectMaskStop1Position,
                                   value.effectMaskStop2Position, value.effectMaskStop3Position};
            double alphas[4] = {value.effectMaskStop0Alpha, value.effectMaskStop1Alpha,
                                value.effectMaskStop2Alpha, value.effectMaskStop3Alpha};
            for (uint32_t stop = 0; stop < value.effectMaskStopCount; stop++) {
                if (!CjguiEffectFiniteUnit(positions[stop]) || !CjguiEffectFiniteUnit(alphas[stop]) ||
                    (stop > 0 && positions[stop] < positions[stop - 1]))
                    return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
            }
        } else if (value.effectMaskStopCount != 0) {
            return CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED;
        }
        ends[depth++] = index + value.effectGroupSubtreeCount;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static NSRect CjguiEffectNodeOutputBounds(CJGuiInternalSession *ctx,
                                         CJGuiInternalComposableSceneNode *node) {
    CjguiInternalRendererComposableNode value = node.node;
    NSRect output = NSZeroRect;
    NSRect visualClip = CjguiComposableVisualClipBounds(node);
    if (value.width > 0 && value.height > 0) {
        // The effect target must cover the actual painted extent. Scale is
        // applied before rotation around the visual centre; the conservative
        // rotation hull is enough for a target/ROI and is then bounded by the
        // inherited clip chain, exactly like the submitted quads.
        NSRect painted = CjguiComposableRotationBounds(
            CjguiComposableMetalRotation(node), CjguiComposableVisualNodeRect(node));
        output = NSIntersectionRect(painted, visualClip);
    }
    if (value.shadowPresent && value.shadowAlpha > 0.0) {
        NSRect shadow = CjguiComposableShadowOutputRect(node);
        uint32_t count = CjguiComposableClipConstraintCount(value);
        for (uint32_t clip = 0; clip < count && !NSIsEmptyRect(shadow); clip++) {
            CGFloat x, y, width, height, radius;
            CjguiComposableVisualClipConstraintAt(node, clip, &x, &y, &width, &height, &radius);
            shadow = NSIntersectionRect(shadow, NSMakeRect(x, y, width, height));
        }
        if (!NSIsEmptyRect(shadow)) output = NSIsEmptyRect(output) ? shadow : NSUnionRect(output, shadow);
    }
    // Native input decorations are paint, not layout, but can extend a pixel
    // beyond the text body's clip before their own shader applies that clip.
    NSArray<NSValue *> *decorationRects = [CjguiEffectiveTransferTextSelectionRects(ctx, node)
                                             arrayByAddingObjectsFromArray:(node.textMarkedRects ?: @[])];
    for (NSValue *rectValue in decorationRects) {
        NSRect rect = NSIntersectionRect(rectValue.rectValue, visualClip);
        if (!NSIsEmptyRect(rect)) output = NSIsEmptyRect(output) ? rect : NSUnionRect(output, rect);
    }
    for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
        NSValue *rectValue = decoration[@"rect"];
        if (![rectValue isKindOfClass:NSValue.class]) continue;
        NSRect rect = NSIntersectionRect(rectValue.rectValue, visualClip);
        if (!NSIsEmptyRect(rect)) output = NSIsEmptyRect(output) ? rect : NSUnionRect(output, rect);
    }
    NSRect caret = NSIntersectionRect(CjguiEffectiveTransferTextCaretRect(ctx, node), visualClip);
    if (!NSIsEmptyRect(caret)) output = NSIsEmptyRect(output) ? caret : NSUnionRect(output, caret);
    NSRect scrollbar = NSIntersectionRect(node.textScrollbarRect, visualClip);
    if (!NSIsEmptyRect(scrollbar)) output = NSIsEmptyRect(output) ? scrollbar : NSUnionRect(output, scrollbar);
    return output;
}

static NSRect CjguiEffectGroupOutputBounds(CJGuiInternalSession *ctx,
                                          NSArray<CJGuiInternalComposableSceneNode *> *nodes,
                                          NSUInteger start, NSUInteger end) {
    NSRect output = NSZeroRect;
    for (NSUInteger index = start; index < end;) {
        CjguiInternalRendererComposableNode value = nodes[index].node;
        NSRect next = NSZeroRect;
        if (index != start && value.effectGroupPresent) {
            NSUInteger childEnd = index + value.effectGroupSubtreeCount;
            next = CjguiEffectGroupOutputBounds(ctx, nodes, index, childEnd);
            index = childEnd;
        } else {
            next = CjguiEffectNodeOutputBounds(ctx, nodes[index]);
            index++;
        }
        if (!NSIsEmptyRect(next)) output = NSIsEmptyRect(output) ? next : NSUnionRect(output, next);
    }
    CjguiInternalRendererComposableNode group = nodes[start].node;
    if (group.effectMaskPresent && !NSIsEmptyRect(output))
        // Content, the mask shader and its allocated target share the same
        // accepted visual coordinates, including inherited translations.
        output = NSIntersectionRect(output, CjguiComposableVisualNodeRect(nodes[start]));
    return output;
}

static uint64_t CjguiEffectHashBytes(uint64_t hash, const void *bytes, NSUInteger length) {
    const uint8_t *cursor = (const uint8_t *)bytes;
    for (NSUInteger index = 0; index < length; index++) {
        hash ^= cursor[index];
        hash *= UINT64_C(1099511628211);
    }
    return hash;
}

static uint64_t CjguiEffectHashString(uint64_t hash, NSString *value) {
    NSData *data = [(value ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    uint64_t size = data.length;
    hash = CjguiEffectHashBytes(hash, &size, sizeof(size));
    return CjguiEffectHashBytes(hash, data.bytes, data.length);
}

static uint64_t CjguiEffectHashRectArray(uint64_t hash, NSArray<NSValue *> *rects) {
    uint64_t count = rects.count;
    hash = CjguiEffectHashBytes(hash, &count, sizeof(count));
    for (NSValue *value in rects) {
        NSRect rect = value.rectValue;
        hash = CjguiEffectHashBytes(hash, &rect, sizeof(rect));
    }
    return hash;
}

// Both foreground targets and sampled backdrops depend on these exact node
// paint inputs. Keep one list: native decorations, texture generations and
// their sampled rectangles cannot silently diverge between the two caches.
static uint64_t CjguiEffectHashPaintNodeForSession(CJGuiInternalSession *ctx, uint64_t hash,
                                                   CJGuiInternalComposableSceneNode *node,
                                                   CjguiInternalRendererComposableNode value) {
    value.projectionVersion = 0;
    hash = CjguiEffectHashBytes(hash, &value, sizeof(value));
    // The accepted visual transform lives beside the legacy integer POD.
    // Both a group's rendered content and a backdrop's earlier paint prefix
    // depend on it even when the quantized target/sample ROI is unchanged.
    // Hash values explicitly, avoiding padding in the FFI sidecar.
    double visual[12] = {node.geometry.translateX, node.geometry.translateY,
                         node.geometry.scaleX, node.geometry.scaleY,
                         node.geometry.clip0X, node.geometry.clip0Y,
                         node.geometry.clip1X, node.geometry.clip1Y,
                         node.geometry.clip2X, node.geometry.clip2Y,
                         node.geometry.clip3X, node.geometry.clip3Y};
    hash = CjguiEffectHashBytes(hash, visual, sizeof(visual));
    hash = CjguiEffectHashString(hash, node.semanticId);
    hash = CjguiEffectHashString(hash, node.label);
    hash = CjguiEffectHashString(hash, node.value);
    hash = CjguiEffectHashString(hash, node.styleRunsSignature);
    hash = CjguiEffectHashString(hash, node.textTextureCacheKey);
    hash = CjguiEffectHashString(hash, node.imageTextureContentKey);
    uintptr_t resources[2] = {(uintptr_t)node.textTexture, (uintptr_t)node.imageTexture};
    hash = CjguiEffectHashBytes(hash, resources, sizeof(resources));
    uint64_t imageResourceVersion = node.imageResourceVersion;
    hash = CjguiEffectHashBytes(hash, &imageResourceVersion, sizeof(imageResourceVersion));
    uint64_t tileCount = node.textTileTextures.count;
    hash = CjguiEffectHashBytes(hash, &tileCount, sizeof(tileCount));
    for (id<MTLTexture> tile in node.textTileTextures) {
        uintptr_t pointer = (uintptr_t)tile;
        hash = CjguiEffectHashBytes(hash, &pointer, sizeof(pointer));
    }
    hash = CjguiEffectHashRectArray(hash, CjguiEffectiveTransferTextSelectionRects(ctx, node));
    NSArray<NSDictionary *> *declared = CjguiEffectiveDeclaredSelectionDecorations(ctx, node);
    uint64_t declaredCount = declared.count;
    hash = CjguiEffectHashBytes(hash, &declaredCount, sizeof(declaredCount));
    for (NSDictionary *decoration in declared) {
        NSRect rect = [decoration[@"rect"] rectValue];
        vector_float4 color = CjguiMetalColorFromNSColor(decoration[@"color"]);
        hash = CjguiEffectHashBytes(hash, &rect, sizeof(rect));
        hash = CjguiEffectHashBytes(hash, &color, sizeof(color));
    }
    hash = CjguiEffectHashRectArray(hash, node.textMarkedRects);
    hash = CjguiEffectHashRectArray(hash, node.textTileRects);
    NSRect decorationRects[3] = {node.textTextureRect, CjguiEffectiveTransferTextCaretRect(ctx, node), node.textScrollbarRect};
    hash = CjguiEffectHashBytes(hash, decorationRects, sizeof(decorationRects));
    BOOL caretIsDeclared = node.textCaretIsDeclared;
    hash = CjguiEffectHashBytes(hash, &caretIsDeclared, sizeof(caretIsDeclared));
    BOOL caretHidden = node.textCaretHidden;
    hash = CjguiEffectHashBytes(hash, &caretHidden, sizeof(caretHidden));
    BOOL hasVector = node.hasVectorGeometry;
    hash = CjguiEffectHashBytes(hash, &hasVector, sizeof(hasVector));
    // The immutable copied vector value determines the lazily uploaded GPU
    // buffer. Do not hash the buffer pointer: first encoding may create it
    // after this signature is calculated, causing a false miss next frame.
    return hash;
}

// Tests and context-free fixtures retain the original declaration-only key.
// Production cache callers pass their session through the contextual form.
static uint64_t CjguiEffectHashPaintNode(uint64_t hash,
                                         CJGuiInternalComposableSceneNode *node,
                                         CjguiInternalRendererComposableNode value) {
    return CjguiEffectHashPaintNodeForSession(NULL, hash, node, value);
}

static uint64_t CjguiEffectHashPaintEnvironment(uint64_t hash, NSSize viewSize,
                                                 CGSize drawableSize, BOOL multisample) {
    double scale[2] = {drawableSize.width / MAX(1.0, viewSize.width),
                       drawableSize.height / MAX(1.0, viewSize.height)};
    uint64_t drawable[3] = {(uint64_t)drawableSize.width, (uint64_t)drawableSize.height,
                            multisample ? 4u : 1u};
    hash = CjguiEffectHashBytes(hash, drawable, sizeof(drawable));
    hash = CjguiEffectHashBytes(hash, scale, sizeof(scale));
    vector_float4 selection = CjguiMetalColorFromNSColor(CjguiComposablePlatformSelectionColor());
    vector_float4 accent = CjguiMetalColorFromNSColor(NSColor.keyboardFocusIndicatorColor);
    hash = CjguiEffectHashBytes(hash, &selection, sizeof(selection));
    return CjguiEffectHashBytes(hash, &accent, sizeof(accent));
}

// A complete source key, not sceneVersion: the root's final group settings
// are deliberately excluded so an opacity/mask/blend-only update reuses its
// transparent content. Descendant group settings remain in the bytes and
// invalidate ancestors. Native text decorations and resource generations are
// included even when Cangjie's scene tree did not change.
static NSString *CjguiEffectContentSignature(CJGuiInternalSession *ctx,
                                             NSArray<CJGuiInternalComposableSceneNode *> *nodes,
                                             NSUInteger start, NSUInteger end,
                                             uint32_t x, uint32_t y, uint32_t width, uint32_t height,
                                             BOOL multisample, NSSize viewSize, CGSize drawableSize) {
    uint64_t hash = UINT64_C(1469598103934665603);
    uint64_t geometry[5] = {x, y, width, height, multisample ? 4 : 1};
    hash = CjguiEffectHashBytes(hash, geometry, sizeof(geometry));
    hash = CjguiEffectHashPaintEnvironment(hash, viewSize, drawableSize, multisample);
    for (NSUInteger index = start; index < end; index++) {
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        value.projectionVersion = 0;
        if (index == start) {
            value.effectGroupOpacity = 1.0;
            value.effectGroupBlendMode = 0;
            value.effectMaskPresent = 0;
            value.effectMaskStopCount = 0;
            value.effectMaskStartX = value.effectMaskStartY = 0.0;
            value.effectMaskEndX = value.effectMaskEndY = 0.0;
            value.effectMaskStop0Position = value.effectMaskStop0Alpha = 0.0;
            value.effectMaskStop1Position = value.effectMaskStop1Alpha = 0.0;
            value.effectMaskStop2Position = value.effectMaskStop2Alpha = 0.0;
            value.effectMaskStop3Position = value.effectMaskStop3Alpha = 0.0;
            value.effectBackdropBlurRadiusPoints = 0;
            value.effectBackdropBlurFallback = 0;
        }
        hash = CjguiEffectHashPaintNodeForSession(ctx, hash, node, value);
    }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)hash];
}

static uint64_t CjguiEffectLiveTargetBytes(CJGuiInternalMetalView *view) {
    uint64_t bytes = 0;
    // Enumerate the weak ledger directly. allObjects creates an autoreleased
    // strong array, which would itself keep retired targets alive for the
    // enclosing run-loop pool and make the budget observation change lifetime.
    for (CJGuiInternalComposableEffectTarget *target in view.effectTargetLedger) {
        if (target.byteCount > UINT64_MAX - bytes) return UINT64_MAX;
        bytes += target.byteCount;
    }
#ifdef CJGUI_INTERNAL_TESTING
    view.testEffectTargetCurrentBytes = bytes;
    if (bytes > view.testEffectTargetPeakBytes) view.testEffectTargetPeakBytes = bytes;
#endif
    return bytes;
}

static BOOL CjguiEffectPixelBounds(NSRect bounds, NSSize viewSize, CGSize drawableSize,
                                   uint32_t *outX, uint32_t *outY, uint32_t *outWidth, uint32_t *outHeight) {
    *outX = *outY = *outWidth = *outHeight = 0;
    if (NSIsEmptyRect(bounds) || viewSize.width <= 0.0 || viewSize.height <= 0.0 ||
        drawableSize.width <= 0.0 || drawableSize.height <= 0.0) return YES;
    double scaleX = drawableSize.width / viewSize.width, scaleY = drawableSize.height / viewSize.height;
    double left = MAX(0.0, floor(NSMinX(bounds) * scaleX));
    double top = MAX(0.0, floor(NSMinY(bounds) * scaleY));
    double right = MIN(drawableSize.width, ceil(NSMaxX(bounds) * scaleX));
    double bottom = MIN(drawableSize.height, ceil(NSMaxY(bounds) * scaleY));
    if (right <= left || bottom <= top) return YES;
    if (!isfinite(left) || !isfinite(top) || !isfinite(right) || !isfinite(bottom) ||
        right - left > CjguiEffectTargetDimensionCapacity ||
        bottom - top > CjguiEffectTargetDimensionCapacity ||
        (right - left) * (bottom - top) > CjguiEffectTargetPixelCapacity ||
        right > UINT32_MAX || bottom > UINT32_MAX) return NO;
    *outX = (uint32_t)left;
    *outY = (uint32_t)top;
    *outWidth = (uint32_t)(right - left);
    *outHeight = (uint32_t)(bottom - top);
    return YES;
}

// First local slice: fully retained ordinary row paint. No clip ancestry is
// inferred from slot order. Each constraint either provably does not affect
// the complete primitive support or is the primitive's identical own rounded
// boundary, which stays in the normalized pass. Edge crops use generic paint.
static BOOL CjguiEffectRectInsideRoundedClip(NSRect support, NSRect clip, CGFloat radius) {
    if (NSIsEmptyRect(support)) return YES;
    if (NSIsEmptyRect(clip) || NSMinX(support) < NSMinX(clip) || NSMinY(support) < NSMinY(clip) ||
        NSMaxX(support) > NSMaxX(clip) || NSMaxY(support) > NSMaxY(clip)) return NO;
    CGFloat r = MIN(MAX(0.0, radius), MIN(NSWidth(clip), NSHeight(clip)) / 2.0);
    if (r == 0.0) return YES;
    for (uint32_t corner = 0; corner < 4; corner++) {
        CGFloat x = corner & 1 ? NSMaxX(support) : NSMinX(support);
        CGFloat y = corner & 2 ? NSMaxY(support) : NSMinY(support);
        CGFloat qx = fabs(x - NSMidX(clip)) - (NSWidth(clip) / 2.0 - r);
        CGFloat qy = fabs(y - NSMidY(clip)) - (NSHeight(clip) / 2.0 - r);
        CGFloat distance = hypot(MAX(qx, 0.0), MAX(qy, 0.0)) + MIN(MAX(qx, qy), 0.0) - r;
        if (!isfinite(distance) || distance > 0.0) return NO;
    }
    return YES;
}

static NSRect CjguiEffectTextWorldRect(CJGuiInternalComposableSceneNode *node, NSRect rect) {
    return NSOffsetRect(rect, node.geometry.translateX, node.geometry.translateY);
}

static BOOL CjguiEffectLocalTextIsComplete(CJGuiInternalComposableSceneNode *node) {
    if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) return YES;
    if (CjguiComposableGpuTextValue(node).length == 0) return YES;
    NSRect body = CjguiComposableTextNodeLayoutRect(node);
    NSUInteger count = node.textTileTextures.count ?: (node.textTexture ? 1u : 0u);
    if (count == 0 || count > 64 || (node.textTileTextures.count && node.textTileRects.count != count)) return NO;
    CGFloat area = 0.0;
    for (NSUInteger i = 0; i < count; i++) {
        NSRect rect = node.textTileTextures.count ? node.textTileRects[i].rectValue : node.textTextureRect;
        if (NSIsEmptyRect(rect) || !NSEqualRects(NSIntersectionRect(rect, body), rect)) return NO;
        area += NSWidth(rect) * NSHeight(rect);
        for (NSUInteger j = 0; j < i; j++) {
            NSRect previous = node.textTileTextures.count ? node.textTileRects[j].rectValue : node.textTextureRect;
            if (!NSIsEmptyRect(NSIntersectionRect(rect, previous))) return NO;
        }
    }
    return isfinite(area) && area == NSWidth(body) * NSHeight(body);
}

static void CjguiEffectLocalSetClip(CjguiInternalRendererComposableNode *v,
    CjguiInternalRendererComposableGeometry *g, uint32_t i, NSRect rect, double radius) {
    // Integer POD + exact fractional sidecar, including negative origins.
    int64_t x = (int64_t)floor(NSMinX(rect)), y = (int64_t)floor(NSMinY(rect));
    double dx = NSMinX(rect) - x, dy = NSMinY(rect) - y;
    switch (i) {
        case 0: v->clip0X=x; v->clip0Y=y; v->clip0Width=NSWidth(rect); v->clip0Height=NSHeight(rect);
            v->clip0CornerRadius=radius; g->clip0X=dx; g->clip0Y=dy; break;
        case 1: v->clip1X=x; v->clip1Y=y; v->clip1Width=NSWidth(rect); v->clip1Height=NSHeight(rect);
            v->clip1CornerRadius=radius; g->clip1X=dx; g->clip1Y=dy; break;
        case 2: v->clip2X=x; v->clip2Y=y; v->clip2Width=NSWidth(rect); v->clip2Height=NSHeight(rect);
            v->clip2CornerRadius=radius; g->clip2X=dx; g->clip2Y=dy; break;
        default: v->clip3X=x; v->clip3Y=y; v->clip3Width=NSWidth(rect); v->clip3Height=NSHeight(rect);
            v->clip3CornerRadius=radius; g->clip3X=dx; g->clip3Y=dy; break;
    }
}

static NSArray<CJGuiInternalComposableSceneNode *> *CjguiEffectLocalPaintNodes(
    CJGuiInternalSession *ctx, NSArray<CJGuiInternalComposableSceneNode *> *nodes,
    NSUInteger start, NSUInteger end, NSSize viewSize, CGSize drawableSize,
    uint32_t *x, uint32_t *y, uint32_t *width, uint32_t *height,
    double *exactPixelX, double *exactPixelY, const char **reason) {
    *reason = "unsupported";
    CJGuiInternalComposableSceneNode *root = nodes[start];
    if (root.node.effectBackdropBlurRadiusPoints) { *reason="backdrop"; return nil; }
    NSRect bounds = CjguiComposableVisualNodeRect(root);
    double scaleX = drawableSize.width / MAX(1.0, viewSize.width);
    double scaleY = drawableSize.height / MAX(1.0, viewSize.height);
    if (!isfinite(scaleX) || !isfinite(scaleY) || scaleX <= 0 || scaleY <= 0) return nil;
    NSRect drawable = NSMakeRect(0, 0, viewSize.width, viewSize.height);
    NSMutableArray<CJGuiInternalComposableSceneNode *> *local = [NSMutableArray array];
    // Complete raw support precedes clipping and pixel quantization.
    for (NSUInteger i = start; i < end; i++) {
        CJGuiInternalComposableSceneNode *node = nodes[i];
        CjguiInternalRendererComposableNode v = node.node;
        // This fast path only rebases translated paint inputs. Its target
        // allocation still uses the unrotated body/support (the original
        // rect clips cannot cover a rotated quad), its private clones start
        // from zero geometry and restore only translation/clip, and its cache
        // identity describes that normalized local content. Scale or rotation
        // therefore must use the generic effect path, whose output bounds and
        // content signature already include the transform. Pure translation,
        // including fractional placement, keeps the local reuse.
        double paintScaleX = isfinite(node.geometry.scaleX) && node.geometry.scaleX > 0.0
            ? node.geometry.scaleX : 1.0;
        double paintScaleY = isfinite(node.geometry.scaleY) && node.geometry.scaleY > 0.0
            ? node.geometry.scaleY : 1.0;
        if (paintScaleX != 1.0 || paintScaleY != 1.0 ||
            (isfinite(v.rotateDegrees) && v.rotateDegrees != 0.0)) {
            *reason = "non_translation_transform";
            return nil;
        }
        if ((i != start && v.effectGroupPresent) || v.effectBackdropBlurRadiusPoints || v.shadowPresent ||
            node.hasVectorGeometry || v.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
            v.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
            v.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            *reason="unsupported_paint"; return nil;
        }
        if (CjguiEffectiveTransferTextSelectionRects(ctx,node).count ||
            CjguiEffectiveDeclaredSelectionDecorations(ctx,node).count || node.textMarkedRects.count ||
            !NSIsEmptyRect(CjguiEffectiveTransferTextCaretRect(ctx,node)) || !NSIsEmptyRect(node.textScrollbarRect)) {
            *reason="input_decoration"; return nil;
        }
        if (!CjguiEffectLocalTextIsComplete(node)) { *reason="incomplete_text_resource"; return nil; }
        NSRect body = CjguiComposableVisualNodeRect(node);
        if (NSIsEmptyRect(body)) { *reason="empty_node"; return nil; }
        NSRect support = NSZeroRect;
        if (v.fillAlpha > 0.0 || (v.borderAlpha > 0.0 && v.borderWidth) || v.gradientPresent) support = body;
        if (node.textTexture) {
            NSRect rect = NSIntersectionRect(CjguiEffectTextWorldRect(node,node.textTextureRect),body);
            support = NSIsEmptyRect(support) ? rect : NSUnionRect(support,rect);
        }
        for (NSValue *tile in node.textTileRects) {
            NSRect rect = NSIntersectionRect(CjguiEffectTextWorldRect(node,tile.rectValue),body);
            support = NSIsEmptyRect(support) ? rect : NSUnionRect(support,rect);
        }
        if (!NSIsEmptyRect(support) && !CjguiEffectRectInsideRoundedClip(support,drawable,0)) {
            *reason="drawable_crop"; return nil;
        }
        uint32_t count = CjguiComposableClipConstraintCount(v);
        for (uint32_t c = 0; c < count; c++) {
            CGFloat cx,cy,cw,ch,radius;
            CjguiComposableVisualClipConstraintAt(node,c,&cx,&cy,&cw,&ch,&radius);
            NSRect clip = NSMakeRect(cx,cy,cw,ch);
            BOOL ownRounded = NSEqualRects(clip,body) && radius >= 0 && radius <= v.cornerRadius;
            if (!ownRounded && !CjguiEffectRectInsideRoundedClip(support,clip,radius)) {
                *reason=radius > 0 ? "rounded_crop" : "clip_crop"; return nil;
            }
        }
        // Allocate the bounded complete node quads, including transparent
        // layout roots. Their own shapes/text shaders retain their boundaries.
        bounds = NSUnionRect(bounds,body);
    }
    // The group's own clip is also an allocation/composite dependency even
    // when its background happens to be transparent. A complete generation
    // must not bypass a smaller group aperture by considering only children.
    uint32_t rootClips=CjguiComposableClipConstraintCount(root.node);
    for(uint32_t c=0;c<rootClips;c++) {
        CGFloat cx,cy,cw,ch,radius;
        CjguiComposableVisualClipConstraintAt(root,c,&cx,&cy,&cw,&ch,&radius);
        NSRect clip=NSMakeRect(cx,cy,cw,ch);
        BOOL ownRounded=NSEqualRects(clip,bounds) && radius >= 0 && radius <= root.node.cornerRadius;
        if(!ownRounded && !CjguiEffectRectInsideRoundedClip(bounds,clip,radius)) {
            *reason=radius>0 ? "group_rounded_crop" : "group_clip_crop"; return nil;
        }
    }
    if (!CjguiEffectRectInsideRoundedClip(bounds,drawable,0) ||
        !CjguiEffectPixelBounds(bounds,viewSize,drawableSize,x,y,width,height) || !*width || !*height) {
        *reason="full_bounds_crop_or_capacity"; return nil;
    }
    // The complete foreground is painted at its own origin. Device-pixel
    // phase belongs to the final quad, not to the immutable content texture.
    double originX = NSMinX(bounds), originY = NSMinY(bounds);
    *exactPixelX = originX * scaleX;
    *exactPixelY = originY * scaleY;
    // World-space union/subtraction can leave a sub-ULP residue at an
    // integral local extent (54 -> 54.000000000000014 during scrolling).
    // Use the same float precision as the private GPU paint coordinates
    // below before rounding the allocation up. Placement remains exact;
    // representable fractional extents still require their extra pixel.
    *width = (uint32_t)ceil((double)(float)(NSWidth(bounds) * scaleX));
    *height = (uint32_t)ceil((double)(float)(NSHeight(bounds) * scaleY));
    // Clones are private paint inputs. Accepted source/geometry/resources are
    // never temporarily changed for a content pass.
    for (NSUInteger i = start; i < end; i++) {
        CJGuiInternalComposableSceneNode *source = nodes[i];
        CJGuiInternalComposableSceneNode *copy = CjguiCloneComposableSceneNode(NULL,source,(uint32_t)(i-start),0);
        CjguiInternalRendererComposableNode v = copy.node;
        CjguiInternalRendererComposableGeometry g = {0};
        NSRect body = CjguiComposableVisualNodeRect(source);
        NSRect localBody = NSOffsetRect(body,-originX,-originY);
        // These are private GPU paint inputs. Canonicalize in the same float
        // precision used by vertices before splitting integral/fractional
        // coordinates, so subtraction noise cannot become a cache identity.
        localBody.origin.x = (double)(float)localBody.origin.x;
        localBody.origin.y = (double)(float)localBody.origin.y;
        v.x = (int64_t)floor(NSMinX(localBody)); v.y = (int64_t)floor(NSMinY(localBody));
        g.translateX = NSMinX(localBody)-v.x; g.translateY = NSMinY(localBody)-v.y;
        v.clipX=v.x; v.clipY=v.y; v.clipWidth=v.width; v.clipHeight=v.height; v.clipCornerRadius=0;
        v.clip0X=v.clip0Y=v.clip0Width=v.clip0Height=0; v.clip0CornerRadius=0;
        v.clip1X=v.clip1Y=v.clip1Width=v.clip1Height=0; v.clip1CornerRadius=0;
        v.clip2X=v.clip2Y=v.clip2Width=v.clip2Height=0; v.clip2CornerRadius=0;
        v.clip3X=v.clip3Y=v.clip3Width=v.clip3Height=0; v.clip3CornerRadius=0;
        uint32_t retained=0;
        uint32_t count=CjguiComposableClipConstraintCount(source.node);
        for (uint32_t c=0;c<count;c++) {
            CGFloat cx,cy,cw,ch,radius;
            CjguiComposableVisualClipConstraintAt(source,c,&cx,&cy,&cw,&ch,&radius);
            NSRect clip=NSMakeRect(cx,cy,cw,ch);
            // Keep actual own rounded constraints. The proven non-operative
            // constraints are replaced by this stable complete own quad.
            if (radius > 0 && NSEqualRects(clip,body)) {
                NSRect localClip = NSOffsetRect(clip,-originX,-originY);
                localClip.origin.x = (double)(float)localClip.origin.x;
                localClip.origin.y = (double)(float)localClip.origin.y;
                CjguiEffectLocalSetClip(&v,&g,retained++,localClip,radius);
            }
        }
        if (!retained) CjguiEffectLocalSetClip(&v,&g,retained++,localBody,0);
        v.clipConstraintCount=retained; g.clipCount=retained;
        copy.node=v; copy.geometry=g;
        double textDX=(double)v.x-(double)source.node.x;
        double textDY=(double)v.y-(double)source.node.y;
        copy.textTextureRect=NSOffsetRect(source.textTextureRect,textDX,textDY);
        NSMutableArray<NSValue *> *tiles=[NSMutableArray array];
        for(NSValue *tile in source.textTileRects)
            [tiles addObject:[NSValue valueWithRect:NSOffsetRect(tile.rectValue,textDX,textDY)]];
        copy.textTileRects=tiles;
        copy.textTileLayoutOrigin=NSMakePoint(v.x,v.y);
        // The raw cache string includes world clip inputs; normalized paint
        // has the same immutable texture identity and exact local clip key.
        copy.textTextureCacheKey=CjguiComposableTextTextureKey(copy,scaleX,scaleY,
            CjguiComposableGpuTextValue(copy),copy.textTextureRect);
        copy.effectTarget=nil; copy.effectLocalNodes=nil;
        [local addObject:copy];
    }
    *reason="eligible";
    return local;
}

static CjguiInternalRendererStatus CjguiPrepareEffectTargets(CJGuiInternalMetalView *view,
                                                               CGSize drawableSize) {
    CJGuiInternalSession *ctx = CjguiLookupSession(view.sessionToken);
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = view.composableNodes;
    NSMutableArray<NSNumber *> *newIndices = [NSMutableArray array];
    NSMutableArray<NSString *> *newSignatures = [NSMutableArray array];
    NSMutableArray<NSValue *> *newRects = [NSMutableArray array];
    NSMutableArray<NSNumber *> *newLocalFlags = [NSMutableArray array];
    uint64_t neededBytes = 0;
    uint64_t liveBytes = CjguiEffectLiveTargetBytes(view);
    BOOL msaa = view.composableUsesMultisampling;
    for (NSUInteger index = 0; index < nodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        if (!value.effectGroupPresent) continue;
        NSRect bounds = CjguiEffectGroupOutputBounds(ctx, nodes, index, index + value.effectGroupSubtreeCount);
        uint32_t x, y, width, height;
        if (!CjguiEffectPixelBounds(bounds, view.bounds.size, drawableSize, &x, &y, &width, &height))
            return CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED;
        if (width == 0 || height == 0) { node.effectTarget = nil; continue; }
        uint32_t localX=0,localY=0,localWidth=0,localHeight=0;
        double localExactPixelX=0.0,localExactPixelY=0.0;
        const char *localReason="unsupported";
        // This preflight uses the same complete paint/environment dependency
        // list as the target key. It only reuses immutable CPU paint inputs;
        // target reuse still requires the original GPU/budget checks below.
        NSString *paintInputSignature = nil;
        BOOL sameLocalPaintInputs = NO;
        CJGuiInternalComposableEffectTarget *previousLocalTarget=node.effectTarget;
        if (node.effectLocalNodes.count == value.effectGroupSubtreeCount &&
            node.effectLocalPaintInputSignature && previousLocalTarget.localForeground &&
            value.effectBackdropBlurRadiusPoints == 0) {
            paintInputSignature=CjguiEffectContentSignature(ctx,nodes,index,
                index+value.effectGroupSubtreeCount,x,y,width,height,msaa,view.bounds.size,drawableSize);
            sameLocalPaintInputs=[paintInputSignature isEqualToString:node.effectLocalPaintInputSignature];
        }
        NSArray<CJGuiInternalComposableSceneNode *> *local = nil;
        if (sameLocalPaintInputs) {
            local=node.effectLocalNodes;
            localX=(uint32_t)node.effectPlacementPixelX;localY=(uint32_t)node.effectPlacementPixelY;
            localWidth=previousLocalTarget.pixelWidth;localHeight=previousLocalTarget.pixelHeight;
            localExactPixelX=node.effectPlacementExactPixelX;localExactPixelY=node.effectPlacementExactPixelY;
            localReason="unchanged_paint_inputs";
        } else {
            local=CjguiEffectLocalPaintNodes(ctx,nodes,index,
                index+value.effectGroupSubtreeCount,view.bounds.size,drawableSize,
                &localX,&localY,&localWidth,&localHeight,&localExactPixelX,&localExactPixelY,&localReason);
            if (local && !paintInputSignature)
                paintInputSignature=CjguiEffectContentSignature(ctx,nodes,index,
                    index+value.effectGroupSubtreeCount,x,y,width,height,msaa,view.bounds.size,drawableSize);
        }
        BOOL isLocal = local != nil;
        node.effectLocalPaintInputSignature=isLocal ? paintInputSignature : nil;
        double phaseX=0.0,phaseY=0.0;
        if(isLocal) {
            NSRect rootRect=CjguiComposableVisualNodeRect(node);
            double px=NSMinX(rootRect)*drawableSize.width/MAX(1.0,view.bounds.size.width);
            double py=NSMinY(rootRect)*drawableSize.height/MAX(1.0,view.bounds.size.height);
            phaseX=px-floor(px); phaseY=py-floor(py);
        }
        if (isLocal) { x=localX; y=localY; width=localWidth; height=localHeight; }
        node.effectLocalNodes=local;
        node.effectPlacementPixelX=x; node.effectPlacementPixelY=y;
        if (isLocal) {
            node.effectPlacementExactPixelX = localExactPixelX;
            node.effectPlacementExactPixelY = localExactPixelY;
        }
        NSString *signature = sameLocalPaintInputs ? previousLocalTarget.contentSignature : (isLocal
            ? [@"local:" stringByAppendingString:CjguiEffectContentSignature(ctx,local,0,local.count,
                0,0,width,height,msaa,view.bounds.size,drawableSize)]
            : CjguiEffectContentSignature(ctx, nodes, index,
                index + value.effectGroupSubtreeCount, x, y, width, height, msaa,
                view.bounds.size, drawableSize));
        CJGuiInternalComposableEffectTarget *old = node.effectTarget;
        if (!old || ![old.contentSignature isEqualToString:signature] || old.invalidatedByGpuFailure)
            old = view.effectGroupCache[@(value.nodeId)];
        if (old && [old.contentSignature isEqualToString:signature] && !old.invalidatedByGpuFailure &&
            old.localForeground == isLocal && old.pixelWidth == width && old.pixelHeight == height &&
            (isLocal ? old.gpuCompleted : (old.pixelX == x && old.pixelY == y))) {
            node.effectTarget = old;
            if(getenv("CJGUI_EFFECT_LOCAL_TRACE")) fprintf(stderr,
                "CJGUI_EFFECT_LOCAL node=%llu eligible=%d reason=%s reuse=1 gpu_ready=%d phase_equal=%d phase=%.17g,%.17g x=%u y=%u bytes=%llu live_bytes=%llu\n",
                (unsigned long long)value.nodeId,isLocal,localReason,old.gpuCompleted,
                isLocal && old.localPhaseX==phaseX && old.localPhaseY==phaseY,phaseX,phaseY,x,y,
                (unsigned long long)old.byteCount,(unsigned long long)CjguiEffectLiveTargetBytes(view));
#ifdef CJGUI_INTERNAL_TESTING
            view.testEffectTargetReuseCount++;
#endif
            continue;
        }
        if(getenv("CJGUI_EFFECT_LOCAL_TRACE")) fprintf(stderr,
            "CJGUI_EFFECT_LOCAL node=%llu eligible=%d reason=%s reuse=0 content_equal=%d gpu_ready=%d phase_equal=%d phase=%.17g,%.17g x=%u y=%u bytes=%llu live_bytes=%llu\n",
            (unsigned long long)value.nodeId,isLocal,localReason,
            old && [old.contentSignature isEqualToString:signature],old.gpuCompleted,
            old.localForeground && isLocal && old.localPhaseX==phaseX && old.localPhaseY==phaseY,
            phaseX,phaseY,x,y,(unsigned long long)((uint64_t)width*height*(msaa?20u:4u)),
            (unsigned long long)CjguiEffectLiveTargetBytes(view));
        node.effectTarget = nil;
        uint64_t pixels = (uint64_t)width * height;
        uint64_t bytes = pixels * (msaa ? 20u : 4u);
        if (bytes > CjguiEffectTargetByteCapacity || neededBytes > CjguiEffectTargetByteCapacity - bytes)
            return CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED;
        neededBytes += bytes;
        [newIndices addObject:@(index)];
        [newSignatures addObject:signature];
        [newRects addObject:[NSValue valueWithRect:NSMakeRect(x, y, width, height)]];
        [newLocalFlags addObject:@(isLocal)];
    }
    if (liveBytes > CjguiEffectTargetByteCapacity ||
        neededBytes > CjguiEffectTargetByteCapacity - liveBytes)
        return CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED;
    for (NSUInteger plan = 0; plan < newIndices.count; plan++) {
        NSRect rect = newRects[plan].rectValue;
        uint32_t width = (uint32_t)rect.size.width, height = (uint32_t)rect.size.height;
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:width height:height mipmapped:NO];
        descriptor.storageMode = MTLStorageModePrivate;
        descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        id<MTLTexture> resolved = [view.device newTextureWithDescriptor:descriptor];
        if (!resolved) return CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED;
        id<MTLTexture> multisample = nil;
        if (msaa) {
            descriptor.textureType = MTLTextureType2DMultisample;
            descriptor.sampleCount = 4;
            descriptor.usage = MTLTextureUsageRenderTarget;
            multisample = [view.device newTextureWithDescriptor:descriptor];
            if (!multisample) return CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED;
        }
        CJGuiInternalComposableEffectTarget *target = [[CJGuiInternalComposableEffectTarget alloc] init];
        target.resolvedTexture = resolved;
        target.multisampleTexture = multisample;
        target.contentSignature = newSignatures[plan];
        target.localForeground = newLocalFlags[plan].boolValue;
        if(target.localForeground) {
            NSRect rootRect=CjguiComposableVisualNodeRect(nodes[newIndices[plan].unsignedIntegerValue]);
            double px=NSMinX(rootRect)*drawableSize.width/MAX(1.0,view.bounds.size.width);
            double py=NSMinY(rootRect)*drawableSize.height/MAX(1.0,view.bounds.size.height);
            target.localPhaseX=px-floor(px); target.localPhaseY=py-floor(py);
        }
        target.pixelX = (uint32_t)rect.origin.x;
        target.pixelY = (uint32_t)rect.origin.y;
        target.pixelWidth = width;
        target.pixelHeight = height;
        target.byteCount = (uint64_t)width * height * (msaa ? 20u : 4u);
        if (getenv("CJGUI_EFFECT_LOCAL_TRACE")) {
            target.traceIdentity=atomic_fetch_add(&gCjguiEffectTraceGeneration,1)+1;
            target.traceSession=view.sessionToken;
            target.traceAllocatedBytes=resolved.allocatedSize+multisample.allocatedSize;
            fprintf(stderr,"CJGUI_EFFECT_LIFETIME event=allocated target=%llu session=%llu node=%llu logical_bytes=%llu allocated_bytes=%llu mono_ns=%llu\n",
                (unsigned long long)target.traceIdentity,(unsigned long long)view.sessionToken,
                (unsigned long long)nodes[newIndices[plan].unsignedIntegerValue].node.nodeId,
                (unsigned long long)target.byteCount,(unsigned long long)target.traceAllocatedBytes,
                (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
        }
        target.needsRedraw = YES;
        [view.effectTargetLedger addObject:target];
        nodes[newIndices[plan].unsignedIntegerValue].effectTarget = target;
        if (getenv("CJGUI_EFFECT_LOCAL_TRACE")) fprintf(stderr,
            "CJGUI_EFFECT_TARGET event=allocated session=%llu scene=%llu node=%llu local=%d bytes=%llu live_bytes=%llu mono_ns=%llu\n",
            (unsigned long long)view.sessionToken, (unsigned long long)ctx.composableSceneVersion,
            (unsigned long long)nodes[newIndices[plan].unsignedIntegerValue].node.nodeId,
            target.localForeground, (unsigned long long)target.byteCount,
            (unsigned long long)CjguiEffectLiveTargetBytes(view),
            (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
#ifdef CJGUI_INTERNAL_TESTING
        view.testEffectTargetAllocationCount++;
#endif
    }
    (void)CjguiEffectLiveTargetBytes(view);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL CjguiEncodeEffectGroupComposite(CJGuiInternalMetalView *view, id<MTLRenderCommandEncoder> encoder,
                                            CGSize drawableSize, CJGuiInternalComposableSceneNode *node);

static uint64_t CjguiUnpaintedInstalledRangeEdit(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node);

static NSRect CjguiComposableClippedBodyRect(CJGuiInternalComposableSceneNode *node,
                                            NSRect visualClip, CjguiMetalRotation rotation) {
    return NSIntersectionRect(
        CjguiComposableRotationBounds(rotation, CjguiComposableVisualNodeRect(node)), visualClip);
}

static BOOL CjguiEncodeComposablePaintNodesRange(id view, NSArray<CJGuiInternalComposableSceneNode *> *paintNodes,
                                            id<MTLRenderCommandEncoder> encoder,
                                            CGSize drawableSize, uint32_t targetX, uint32_t targetY,
                                            uint32_t targetWidth, uint32_t targetHeight,
                                            NSUInteger start, NSUInteger end, NSUInteger ownGroupIndex) {
    CJGuiInternalMetalView *metalView = (CJGuiInternalMetalView *)view;
    if (paintNodes.count == 0 || start >= end) return YES;
    CJGuiInternalSession *ctx = CjguiLookupSession(metalView.sessionToken);
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableShapeNodeCount = 0;
    metalView.testComposableShapeBatchCount = 0;
    metalView.testComposableTextureDrawCount = 0;
    metalView.testComposableShapeVertexBytes = 0;
    metalView.testComposableMaxShapeBatchVertexBytes = 0;
    metalView.testComposableShapeVertexStride = (uint32_t)sizeof(CJGuiInternalMetalVertex);
    metalView.testComposableVectorDrawCount = 0;
    metalView.testComposableVectorBufferUploadCount = 0;
    metalView.testComposableVectorBufferReuseCount = 0;
    metalView.testComposableVectorBufferUploadBytes = 0;
#endif
    if (ownGroupIndex == NSNotFound && !CjguiPreparedFrameProofInstalled(metalView)) return NO;
    BOOL usesMultisampling = metalView.composableUsesMultisampling;
    id<MTLRenderPipelineState> scenePipeline = usesMultisampling
        ? metalView.composableMultisamplePipeline : metalView.composablePipeline;
    if (!scenePipeline) {
        NSError *error = nil;
        NSString *source = CjguiComposableSceneShaderSource();
        uint64_t librarySpan = CjguiFrameCallBegin(ctx, 379);
        id<MTLLibrary> library = [metalView.device newLibraryWithSource:source options:nil error:&error];
        CjguiFrameCallEnd(ctx, 379, librarySpan);
        if (!library) { NSLog(@"cjgui: composable metal library failed %@", error); return NO; }
        MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
        descriptor.vertexFunction = [library newFunctionWithName:@"cjgui_scene_vertex"];
        descriptor.fragmentFunction = [library newFunctionWithName:@"cjgui_scene_fragment"];
        descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        descriptor.sampleCount = usesMultisampling ? 4 : 1;
        // Scene rectangles carry ordinary, non-premultiplied RGBA values from
        // the public Cangjie style.  They must compose in painter order just
        // like image texels, rather than overwriting the drawable with their
        // raw source alpha.
        descriptor.colorAttachments[0].blendingEnabled = YES;
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        uint64_t pipelineSpan = CjguiFrameCallBegin(ctx, 380);
        scenePipeline = [metalView.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
        CjguiFrameCallEnd(ctx, 380, pipelineSpan);
        if (!scenePipeline) { NSLog(@"cjgui: composable metal pipeline failed %@", error); return NO; }
        if (usesMultisampling) metalView.composableMultisamplePipeline = scenePipeline;
        else metalView.composablePipeline = scenePipeline;
#ifdef CJGUI_INTERNAL_TESTING
        if (metalView.testComposablePipelineBuildCount < UINT64_MAX) metalView.testComposablePipelineBuildCount += 1;
#endif
    }
    CGFloat pointWidth = MAX(1.0, metalView.bounds.size.width);
    CGFloat pointHeight = MAX(1.0, metalView.bounds.size.height);
    CGFloat scaleX = drawableSize.width / pointWidth;
    CGFloat scaleY = drawableSize.height / pointHeight;
    [encoder setRenderPipelineState:scenePipeline];
    // Consecutive shape commands share one pipeline and vertex submission.
    // Texture nodes are explicit painter-order boundaries; we flush before
    // them rather than globally sorting by resource or alpha.
    NSMutableData *shapeBatch = [NSMutableData data];
    // Keep the historical six-vertex alignment: it preserves complete
    // rectangle submissions and is also a multiple of three, so vector
    // triangles never split across a `setVertexBytes` boundary.
    const NSUInteger maxShapeVerticesPerUpload =
        ((NSUInteger)CJGUI_INTERNAL_METAL_SET_VERTEX_BYTES_CAPACITY / sizeof(CJGuiInternalMetalVertex) / 6u) * 6u;
    if (maxShapeVerticesPerUpload < 6u) {
        NSLog(@"cjgui: composable shape vertex exceeds Metal setVertexBytes capacity");
        return NO;
    }
    BOOL (^flushShapeBatch)(void) = ^BOOL {
        if (shapeBatch.length == 0) return YES;
        const uint8_t *batchBytes = shapeBatch.bytes;
        NSUInteger remainingVertices = shapeBatch.length / sizeof(CJGuiInternalMetalVertex);
        NSUInteger vertexOffset = 0;
        while (remainingVertices > 0) {
            NSUInteger vertexCount = MIN(maxShapeVerticesPerUpload, remainingVertices);
            NSUInteger byteCount = vertexCount * sizeof(CJGuiInternalMetalVertex);
#ifdef CJGUI_INTERNAL_TESTING
            if (metalView.testComposableShapeBatchCount < UINT32_MAX) metalView.testComposableShapeBatchCount += 1;
            uint64_t bytes = byteCount;
            metalView.testComposableShapeVertexBytes = bytes > UINT64_MAX - metalView.testComposableShapeVertexBytes
                ? UINT64_MAX : metalView.testComposableShapeVertexBytes + bytes;
            metalView.testComposableMaxShapeBatchVertexBytes = MAX(metalView.testComposableMaxShapeBatchVertexBytes, bytes);
#endif
            [encoder setRenderPipelineState:scenePipeline];
            [encoder setVertexBytes:batchBytes + vertexOffset * sizeof(CJGuiInternalMetalVertex) length:byteCount atIndex:0];
            [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:vertexCount];
            vertexOffset += vertexCount;
            remainingVertices -= vertexCount;
        }
        [shapeBatch setLength:0];
        return YES;
    };
    [encoder setViewport:(MTLViewport){-(double)targetX, -(double)targetY,
                                      (double)drawableSize.width, (double)drawableSize.height, 0.0, 1.0}];
    [encoder setScissorRect:(MTLScissorRect){ 0, 0, targetWidth, targetHeight }];
    for (NSUInteger index = start; index < end; index++) {
        CJGuiInternalComposableSceneNode *node = paintNodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        if (index != ownGroupIndex && value.effectGroupPresent) {
            if (!flushShapeBatch()) return NO;
            if (node.effectTarget && !CjguiEncodeEffectGroupComposite(metalView, encoder, drawableSize, node)) return NO;
            [encoder setRenderPipelineState:scenePipeline];
            index += value.effectGroupSubtreeCount - 1;
            continue;
        }
        if (value.width <= 0 || value.height <= 0) continue;
        // An empty own clip (ancestor chain ∩ bounds) hides the node's body,
        // but an outer shadow can still paint outside those bounds and remain
        // visible in the viewport. Gate that case on the shadow's own output
        // range against the ancestor clip chain and the drawable, then submit
        // only the shadow pass; no body pixel can survive the ancestor clip,
        // so fill/border/vector/text/image passes are skipped below.
        NSRect visualClip = CjguiComposableVisualClipBounds(node);
        CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
        // Rotation is paint-only, so the unrotated rect is not a safe
        // visibility bound: a corner can swing into the clip or drawable.
        NSRect visualBody = CjguiComposableClippedBodyRect(node, visualClip, rotation);
        if (NSIsEmptyRect(visualBody)) {
            if (value.shadowPresent == 0 || !(value.shadowAlpha > 0.0)) continue;
            // The shadow output range already contains the paint-only scale, so
            // the bounds helper must only add rotation here.
            CjguiMetalRotation shadowBoundsRotation = rotation;
            shadowBoundsRotation.scaleX = 1.0;
            shadowBoundsRotation.scaleY = 1.0;
            NSRect shadowOutput = CjguiComposableRotationBounds(shadowBoundsRotation,
                                                               CjguiComposableShadowOutputRect(node));
            if (!CjguiComposableShadowOutputIntersectsAncestorClip(node, shadowOutput)) continue;
            if (!CjguiComposableShadowOutputIntersectsDrawable(shadowOutput, scaleX, scaleY, drawableSize)) continue;
            CjguiAppendMetalShadow(shapeBatch, pointWidth, pointHeight, node, value, rotation);
            continue;
        }
        uint64_t sx = (uint64_t)MAX(0.0, floor(NSMinX(visualClip) * scaleX));
        uint64_t sy = (uint64_t)MAX(0.0, floor(NSMinY(visualClip) * scaleY));
        uint64_t ex = (uint64_t)MAX(0.0, ceil(NSMaxX(visualClip) * scaleX));
        uint64_t ey = (uint64_t)MAX(0.0, ceil(NSMaxY(visualClip) * scaleY));
        uint64_t sw = ex > sx ? ex - sx : 0;
        uint64_t sh = ey > sy ? ey - sy : 0;
        if (sx >= drawableSize.width || sy >= drawableSize.height) continue;
        if (sx + sw > drawableSize.width) sw = drawableSize.width - sx;
        if (sy + sh > drawableSize.height) sh = drawableSize.height - sy;
        if (sw == 0 || sh == 0) continue;
        vector_float4 fill = { (float)value.fillRed, (float)value.fillGreen, (float)value.fillBlue, (float)value.fillAlpha };
        vector_float4 border = { (float)value.borderRed, (float)value.borderGreen, (float)value.borderBlue, (float)value.borderAlpha };
        NSUInteger shapeBytesBefore = shapeBatch.length;
        // Outer shadow paints before the node's own fill so the node covers the
        // shadow center, preserving painter order within the node. The shadow
        // quad only obeys the inherited ancestor clip chain.
        CjguiAppendMetalShadow(shapeBatch, pointWidth, pointHeight, node, value, rotation);
        CjguiAppendMetalShape(shapeBatch, pointWidth, pointHeight, node, value,
                              CjguiComposableVisualNodeRect(node), fill, border, rotation);
        // A vector's immutable local topology lives in its own retained Metal
        // buffer. Flush preceding generic shapes at this exact painter-order
        // boundary, then bind only the compact topology plus one small node
        // uniform; never expand it into 176-byte generic vertices each frame.
        if (node.hasVectorGeometry) {
            if (!flushShapeBatch()) return NO;
            if (!CjguiEncodeMetalVectorShape(encoder, pointWidth, pointHeight, metalView, node)) return NO;
            [encoder setRenderPipelineState:scenePipeline];
        }
#ifdef CJGUI_INTERNAL_TESTING
        if (shapeBatch.length > shapeBytesBefore && metalView.testComposableShapeNodeCount < UINT32_MAX) {
            metalView.testComposableShapeNodeCount += 1;
        }
        // The comparison path is still legal: every complete rectangle is
        // uploaded as six vertices, well below Metal's 4 KiB setVertexBytes
        // ceiling. It differs only in submission granularity; painter order,
        // vertex data and all resource boundaries stay identical.
        if (shapeBatch.length > shapeBytesBefore && metalView.testComposableShapeSubmissionMode == 1) {
            if (!flushShapeBatch()) return NO;
        }
#endif
        if (CjguiComposableNodeHasGpuText(value.nodeKind)) {
            // Selection backgrounds must paint after this node's fill but
            // before its immutable glyph texture. Foreground decorations are
            // appended after the texture and flushed before the next scene
            // node, preserving the same per-node painter order as a fully
            // rasterized active input.
            NSUInteger decorationsBefore = shapeBatch.length;
            vector_float4 selectionFill = CjguiMetalColorFromNSColor(CjguiComposablePlatformSelectionColor());
            for (NSValue *valueRect in CjguiEffectiveTransferTextSelectionRects(ctx, node)) {
                CjguiAppendMetalTextDecoration(shapeBatch, pointWidth, pointHeight, node, valueRect.rectValue, selectionFill);
            }
            for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
                NSValue *valueRect = decoration[@"rect"];
                NSColor *color = decoration[@"color"];
                if (![valueRect isKindOfClass:NSValue.class] || ![color isKindOfClass:NSColor.class]) continue;
                vector_float4 fill = CjguiMetalColorFromNSColor(color);
                fill.w *= (float)value.textAlpha;
                CjguiAppendMetalTextDecoration(shapeBatch, pointWidth, pointHeight, node, valueRect.rectValue, fill);
            }
            CjguiTraceSingleLinePlacement(ctx,node,3);
            BOOL hasTextTexture = node.textTexture || node.textTileTextures.count > 0;
            if (hasTextTexture && !flushShapeBatch()) return NO;
            if (hasTextTexture && !CjguiEnsureComposableImagePipeline(metalView)) return NO;
            if (hasTextTexture) [encoder setRenderPipelineState:usesMultisampling
                ? metalView.composableMultisampleImagePipeline : metalView.composableImagePipeline];
#ifdef CJGUI_INTERNAL_TESTING
            if (hasTextTexture && metalView.testComposableTextureDrawCount < UINT32_MAX)
                metalView.testComposableTextureDrawCount += 1;
#endif
            NSRect textureRect = node.textTextureRect;
            if (node.textTexture && !NSIsEmptyRect(textureRect)) {
                CjguiEncodeMetalTexture(encoder, pointWidth, pointHeight,
                                        NSMinX(textureRect), NSMinY(textureRect),
                                        NSWidth(textureRect), NSHeight(textureRect), node.textTexture, node, YES,
                                        (float)value.textAlpha);
            }
            for (NSUInteger tileIndex = 0; tileIndex < node.textTileTextures.count; tileIndex++) {
                NSRect tileRect = node.textTileRects[tileIndex].rectValue;
                CjguiEncodeMetalTexture(encoder, pointWidth, pointHeight,
                                        NSMinX(tileRect), NSMinY(tileRect),
                                        NSWidth(tileRect), NSHeight(tileRect),
                                        node.textTileTextures[tileIndex], node, YES, (float)value.textAlpha);
            }
            if (ownGroupIndex == NSUIntegerMax &&
                value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                ((node.textTexture && !NSIsEmptyRect(textureRect)) || node.textTileTextures.count)) {
                uint64_t edit = CjguiUnpaintedInstalledRangeEdit(ctx,node);
                if (edit) metalView.encodedInstalledRangeEditGeneration = edit;
            }
            if (hasTextTexture) [encoder setRenderPipelineState:scenePipeline];
            vector_float4 foregroundFill = CjguiMetalColorFromNSColor(NSColor.keyboardFocusIndicatorColor);
            // An owner-declared caret keeps the colour it had while it was baked into the body
            // texture (the node's own text colour, opaque -- the texture is rasterized opaque
            // and re-multiplied by textAlpha at encode). The accent colour stays for composition
            // underlines and for the caret the hidden proxy derives for itself.
            vector_float4 caretFill = { (float)value.textRed, (float)value.textGreen, (float)value.textBlue, 1.0f };
            for (NSValue *valueRect in node.textMarkedRects) {
                CjguiAppendMetalTextDecoration(shapeBatch, pointWidth, pointHeight, node, valueRect.rectValue, foregroundFill);
            }
            if (!node.textCaretHidden) {
                CjguiAppendMetalTextDecoration(shapeBatch, pointWidth, pointHeight, node,
                                               CjguiEffectiveTransferTextCaretRect(ctx, node),
                                               node.textCaretIsDeclared ? caretFill : foregroundFill);
            }
            vector_float4 scrollbarFill = {0.75f, 0.75f, 0.75f, 0.48f};
            CjguiAppendMetalTextDecoration(shapeBatch, pointWidth, pointHeight, node, node.textScrollbarRect, scrollbarFill);
            if (shapeBatch.length > decorationsBefore && !flushShapeBatch()) return NO;
            [encoder setRenderPipelineState:scenePipeline];
        }
        if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture) {
            if (!flushShapeBatch()) return NO;
            if (!CjguiEnsureComposableImagePipeline(metalView)) return NO;
            if (metalView.encodedImageTextures &&
                [metalView.encodedImageTextures indexOfObjectIdenticalTo:node.imageTexture] == NSNotFound) {
                [metalView.encodedImageTextures addObject:node.imageTexture];
            }
            CGFloat sourceWidth = MAX(1.0, (CGFloat)node.imageTexture.width);
            CGFloat sourceHeight = MAX(1.0, (CGFloat)node.imageTexture.height);
            CGFloat scale = value.imageContentMode == 2 ? MAX((CGFloat)value.width / sourceWidth, (CGFloat)value.height / sourceHeight)
                                                        : MIN((CGFloat)value.width / sourceWidth, (CGFloat)value.height / sourceHeight);
            CGFloat drawWidth = sourceWidth * scale;
            CGFloat drawHeight = sourceHeight * scale;
            [encoder setRenderPipelineState:usesMultisampling
                ? metalView.composableMultisampleImagePipeline : metalView.composableImagePipeline];
#ifdef CJGUI_INTERNAL_TESTING
            if (metalView.testComposableTextureDrawCount < UINT32_MAX) metalView.testComposableTextureDrawCount += 1;
#endif
            CjguiEncodeMetalTexture(encoder, pointWidth, pointHeight,
                                    value.x + ((CGFloat)value.width - drawWidth) / 2.0,
                                    value.y + ((CGFloat)value.height - drawHeight) / 2.0,
                                    drawWidth, drawHeight, node.imageTexture, node, NO, 1.0f);
            [encoder setRenderPipelineState:scenePipeline];
        }
    }
    return flushShapeBatch();
}

static BOOL CjguiEncodeComposableNodesRange(id view, id<MTLRenderCommandEncoder> encoder,
    CGSize drawableSize,uint32_t targetX,uint32_t targetY,uint32_t targetWidth,uint32_t targetHeight,
    NSUInteger start,NSUInteger end,NSUInteger ownGroupIndex) {
    CJGuiInternalMetalView *metalView=(CJGuiInternalMetalView *)view;
    return CjguiEncodeComposablePaintNodesRange(view,metalView.composableNodes,encoder,drawableSize,
        targetX,targetY,targetWidth,targetHeight,start,end,ownGroupIndex);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEncodeComposableNodes(id view, id<MTLRenderCommandEncoder> encoder, CGSize drawableSize) {
    CJGuiInternalMetalView *metalView = (CJGuiInternalMetalView *)view;
    return CjguiEncodeComposableNodesRange(view, encoder, drawableSize, 0, 0,
        (uint32_t)drawableSize.width, (uint32_t)drawableSize.height,
        0, metalView.composableNodes.count, NSUIntegerMax);
}

typedef struct CjguiEffectCompositeVertex {
    vector_float2 position;
    vector_float2 scenePoint;
    vector_float2 texCoord;
} CjguiEffectCompositeVertex;

typedef struct CjguiEffectCompositeUniform {
    vector_float4 maskRect;
    vector_float4 endpoints;
    vector_float4 positions;
    vector_float4 alphas;
    float opacity;
    uint32_t maskPresent;
    uint32_t stopCount;
    uint32_t reserved;
    vector_float4 foregroundPixels;
    vector_float4 backdropPixels;
    vector_float4 scaleAndBackdrop;
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
    vector_float4 clipRadii;
    vector_float4 clipCount;
} CjguiEffectCompositeUniform;

// Phase 0: normal premult source-over. Phases 1 and 2 are adjacent fixed
// blending draws for the exact premult multiply formula. They read the prior
// attachment only via Metal's defined blend unit, not by sampling the bound
// render target in a fragment shader.
static id<MTLRenderPipelineState> CjguiEffectPipeline(CJGuiInternalMetalView *view, uint32_t phase) {
    NSString *key = [NSString stringWithFormat:@"%u-%u", view.composableUsesMultisampling ? 4u : 1u, phase];
    id<MTLRenderPipelineState> pipeline = view.effectPipelines[key];
    if (pipeline) return pipeline;
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct V { float2 position; float2 scenePoint; float2 uv; };\n"
        "struct U { float4 maskRect; float4 endpoints; float4 positions; float4 alphas; float opacity; uint maskPresent; uint stopCount; uint reserved; float4 foregroundPixels; float4 backdropPixels; float4 scaleAndBackdrop; float4 clips[4]; float4 clipRadii; float4 clipCount; };\n"
        "struct O { float4 position [[position]]; float2 point; float2 uv; };\n"
        "vertex O effect_vertex(uint i [[vertex_id]], const device V *v [[buffer(0)]]) { O o; o.position=float4(v[i].position,0,1); o.point=v[i].scenePoint; o.uv=v[i].uv; return o; }\n"
        "float roundedDistance(float2 point, float2 origin, float2 size, float radius) { float r=min(max(radius,0.0),min(size.x,size.y)*0.5); float2 q=abs((point-origin)-size*0.5)-(size*0.5-r); return length(max(q,float2(0.0)))+min(max(q.x,q.y),0.0)-r; }\n"
        "fragment float4 effect_fragment(O in [[stage_in]], constant U &u [[buffer(1)]], texture2d<float> image [[texture(0)]], texture2d<float> backdrop [[texture(1)]]) { constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::nearest); float4 c; if(u.scaleAndBackdrop.z>0.5) { float2 px=in.point*u.scaleAndBackdrop.xy; float4 f=float4(0); if(px.x>=u.foregroundPixels.x&&px.y>=u.foregroundPixels.y&&px.x<u.foregroundPixels.x+u.foregroundPixels.z&&px.y<u.foregroundPixels.y+u.foregroundPixels.w) f=image.sample(s,(px-u.foregroundPixels.xy)/u.foregroundPixels.zw); float4 b=float4(0); if(in.point.x>=u.maskRect.x&&in.point.y>=u.maskRect.y&&in.point.x<u.maskRect.x+u.maskRect.z&&in.point.y<u.maskRect.y+u.maskRect.w&&px.x>=u.backdropPixels.x&&px.y>=u.backdropPixels.y&&px.x<u.backdropPixels.x+u.backdropPixels.z&&px.y<u.backdropPixels.y+u.backdropPixels.w) { bool inside=true; for(uint j=0;j<uint(u.clipCount.x);j++) { if(roundedDistance(in.point,u.clips[j].xy,u.clips[j].zw,u.clipRadii[j])>0.0) { inside=false; break; } } if(inside) b=backdrop.sample(s,(px-u.backdropPixels.xy)/u.backdropPixels.zw); } c=f+(1.0-f.a)*b; } else c=image.sample(s,in.uv); float q=u.opacity; if(u.maskPresent!=0u) { float2 p=in.point; float4 r=u.maskRect; if(p.x<r.x||p.y<r.y||p.x>=r.x+r.z||p.y>=r.y+r.w) q=0.0; else { float2 local=(p-r.xy)/max(r.zw,float2(1e-6)); float2 axis=u.endpoints.zw-u.endpoints.xy; float t=clamp(dot(local-u.endpoints.xy,axis)/dot(axis,axis),0.0,1.0); float a=u.alphas[0]; for(uint i=1u;i<u.stopCount;i++) { if(t<u.positions[i]) { float d=u.positions[i]-u.positions[i-1u]; if(d>0.0) a=mix(u.alphas[i-1u],u.alphas[i],clamp((t-u.positions[i-1u])/d,0.0,1.0)); break; } a=u.alphas[i]; } q*=a; } } return c*q; }\n";
    NSError *error = nil;
    id<MTLLibrary> library = [view.device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: effect metal library failed %@", error); return nil; }
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = [library newFunctionWithName:@"effect_vertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"effect_fragment"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    descriptor.sampleCount = view.composableUsesMultisampling ? 4 : 1;
    descriptor.colorAttachments[0].blendingEnabled = YES;
    descriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    descriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    if (phase == 0) {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    } else if (phase == 1) {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorDestinationColor;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorZero;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    } else {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOneMinusDestinationAlpha;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    }
    pipeline = [view.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!pipeline) { NSLog(@"cjgui: effect pipeline failed %@", error); return nil; }
    view.effectPipelines[key] = pipeline;
#ifdef CJGUI_INTERNAL_TESTING
    view.testComposablePipelineBuildCount++;
#endif
    return pipeline;
}

static BOOL CjguiEncodeEffectGroupComposite(CJGuiInternalMetalView *view, id<MTLRenderCommandEncoder> encoder,
                                            CGSize drawableSize, CJGuiInternalComposableSceneNode *node) {
    CjguiInternalRendererComposableNode value = node.node;
    CJGuiInternalComposableEffectTarget *target = node.effectTarget;
    CJGuiInternalComposableEffectTarget *backdrop = value.effectBackdropBlurRadiusPoints > 0 ? node.backdropTarget : nil;
    BOOL hasForeground = target && target.resolvedTexture && target.pixelWidth > 0 && target.pixelHeight > 0;
    BOOL hasBackdrop = backdrop && backdrop.resolvedTexture && backdrop.pixelWidth > 0 && backdrop.pixelHeight > 0;
    if (!hasForeground && !hasBackdrop) return YES;
    double scaleX = drawableSize.width / MAX(1.0, view.bounds.size.width);
    double scaleY = drawableSize.height / MAX(1.0, view.bounds.size.height);
    double foregroundX=target.localForeground ? node.effectPlacementExactPixelX : target.pixelX;
    double foregroundY=target.localForeground ? node.effectPlacementExactPixelY : target.pixelY;
    double left = hasForeground ? foregroundX : backdrop.pixelX;
    double top = hasForeground ? foregroundY : backdrop.pixelY;
    double right = left + (hasForeground ? target.pixelWidth : backdrop.pixelWidth);
    double bottom = top + (hasForeground ? target.pixelHeight : backdrop.pixelHeight);
    if (hasBackdrop) {
        left = MIN(left, backdrop.pixelX); top = MIN(top, backdrop.pixelY);
        right = MAX(right, backdrop.pixelX + backdrop.pixelWidth);
        bottom = MAX(bottom, backdrop.pixelY + backdrop.pixelHeight);
    }
    CjguiEffectCompositeVertex vertices[6] = {
        {{-1.0f + 2.0f * left / drawableSize.width, 1.0f - 2.0f * top / drawableSize.height},
         {left / scaleX, top / scaleY}, {0, 0}},
        {{-1.0f + 2.0f * right / drawableSize.width, 1.0f - 2.0f * top / drawableSize.height},
         {right / scaleX, top / scaleY}, {1, 0}},
        {{-1.0f + 2.0f * left / drawableSize.width, 1.0f - 2.0f * bottom / drawableSize.height},
         {left / scaleX, bottom / scaleY}, {0, 1}},
        {{-1.0f + 2.0f * right / drawableSize.width, 1.0f - 2.0f * top / drawableSize.height},
         {right / scaleX, top / scaleY}, {1, 0}},
        {{-1.0f + 2.0f * right / drawableSize.width, 1.0f - 2.0f * bottom / drawableSize.height},
         {right / scaleX, bottom / scaleY}, {1, 1}},
        {{-1.0f + 2.0f * left / drawableSize.width, 1.0f - 2.0f * bottom / drawableSize.height},
         {left / scaleX, bottom / scaleY}, {0, 1}},
    };
    CjguiEffectCompositeUniform uniform = {
        .maskRect = {(float)((double)value.x + node.geometry.translateX),
                     (float)((double)value.y + node.geometry.translateY),
                     (float)value.width, (float)value.height},
        .endpoints = {(float)value.effectMaskStartX, (float)value.effectMaskStartY,
                      (float)value.effectMaskEndX, (float)value.effectMaskEndY},
        .positions = {(float)value.effectMaskStop0Position, (float)value.effectMaskStop1Position,
                      (float)value.effectMaskStop2Position, (float)value.effectMaskStop3Position},
        .alphas = {(float)value.effectMaskStop0Alpha, (float)value.effectMaskStop1Alpha,
                   (float)value.effectMaskStop2Alpha, (float)value.effectMaskStop3Alpha},
        .opacity = (float)value.effectGroupOpacity,
        .maskPresent = value.effectMaskPresent,
        .stopCount = value.effectMaskStopCount,
        .foregroundPixels = hasForeground ? (vector_float4){foregroundX, foregroundY, target.pixelWidth, target.pixelHeight} : (vector_float4){0, 0, 0, 0},
        .backdropPixels = hasBackdrop ? (vector_float4){backdrop.pixelX, backdrop.pixelY, backdrop.pixelWidth, backdrop.pixelHeight} : (vector_float4){0, 0, 0, 0},
        .scaleAndBackdrop = {(float)scaleX, (float)scaleY, hasBackdrop ? 1.0f : 0.0f, 0.0f},
    };
    CjguiPopulateMetalVisualClipChain(uniform.clips, &uniform.clipRadii, &uniform.clipCount, node);
    [encoder setVertexBytes:vertices length:sizeof(vertices) atIndex:0];
    [encoder setFragmentBytes:&uniform length:sizeof(uniform) atIndex:1];
    [encoder setFragmentTexture:hasForeground ? target.resolvedTexture : backdrop.resolvedTexture atIndex:0];
    [encoder setFragmentTexture:hasBackdrop ? backdrop.resolvedTexture : nil atIndex:1];
    uint32_t startPhase = value.effectGroupBlendMode == 1 ? 1 : 0;
    uint32_t endPhase = value.effectGroupBlendMode == 1 ? 2 : 0;
    for (uint32_t phase = startPhase; phase <= endPhase; phase++) {
        id<MTLRenderPipelineState> pipeline = CjguiEffectPipeline(view, phase);
        if (!pipeline) return NO;
        [encoder setRenderPipelineState:pipeline];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
#ifdef CJGUI_INTERNAL_TESTING
        view.testEffectCompositeDrawCount++;
#endif
    }
    return YES;
}

static BOOL CjguiComposableSceneHasEffectGroups(NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.node.effectGroupPresent) return YES;
    }
    return NO;
}

// Bottom-up rendering makes every child target available before a parent's
// content pass. Encoding is only a preparation fact: a target stays dirty
// until the command buffer actually submits, and a changed content signature
// allocates a different generation.
static CjguiInternalRendererStatus CjguiEncodeEffectGroupContents(
    CJGuiInternalMetalView *view, id<MTLCommandBuffer> commandBuffer, CGSize drawableSize,
    NSMutableArray<CJGuiInternalComposableEffectTarget *> *redrawnTargets) {
    CjguiInternalRendererStatus prepared = CjguiPrepareEffectTargets(view, drawableSize);
    if (prepared != CJGUI_INTERNAL_RENDERER_OK) return prepared;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = view.composableNodes;
    for (NSUInteger reverse = nodes.count; reverse > 0; reverse--) {
        NSUInteger index = reverse - 1;
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        CJGuiInternalComposableEffectTarget *target = node.effectTarget;
        if (!value.effectGroupPresent || !target || !target.needsRedraw) continue;
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = target.multisampleTexture ?: target.resolvedTexture;
        pass.colorAttachments[0].resolveTexture = target.multisampleTexture ? target.resolvedTexture : nil;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
        pass.colorAttachments[0].storeAction = target.multisampleTexture
            ? MTLStoreActionMultisampleResolve : MTLStoreActionStore;
        id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
        if (!encoder) return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        BOOL encoded = target.localForeground
            ? CjguiEncodeComposablePaintNodesRange(view,node.effectLocalNodes,encoder,drawableSize,
                0,0,target.pixelWidth,target.pixelHeight,0,node.effectLocalNodes.count,0)
            : CjguiEncodeComposableNodesRange(view, encoder, drawableSize,
                target.pixelX, target.pixelY, target.pixelWidth, target.pixelHeight,
                index, index + value.effectGroupSubtreeCount, index);
        [encoder endEncoding];
        if (!encoded) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [redrawnTargets addObject:target];
        if (getenv("CJGUI_EFFECT_LOCAL_TRACE")) fprintf(stderr,
            "CJGUI_EFFECT_TARGET event=encoded session=%llu node=%llu local=%d bytes=%llu live_bytes=%llu mono_ns=%llu\n",
            (unsigned long long)view.sessionToken, (unsigned long long)value.nodeId,
            target.localForeground, (unsigned long long)target.byteCount,
            (unsigned long long)CjguiEffectLiveTargetBytes(view),
            (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
#ifdef CJGUI_INTERNAL_TESTING
        view.testEffectContentRedrawCount++;
        view.testEffectPassCount++;
#endif
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

// The in-app backdrop is the resolved root painter prefix immediately before
// the one admitted blur group. This key deliberately excludes later siblings
// and group foreground, while retaining every actual earlier contributor in
// the sampled halo. Rendering configuration and native decoration colours are
// part of the environment even when sceneVersion does not change.
static NSString *CjguiBackdropSignature(CJGuiInternalMetalView *view, NSUInteger groupIndex,
                                        uint32_t qx, uint32_t qy, uint32_t qw, uint32_t qh,
                                        uint32_t sy, uint32_t sh, uint32_t radius,
                                        float sigmaX, float sigmaY, uint32_t haloX, uint32_t haloY,
                                        CGSize drawableSize, MTLClearColor clearColor) {
    CJGuiInternalSession *ctx = CjguiLookupSession(view.sessionToken);
    uint64_t hash = UINT64_C(1469598103934665603);
    uint64_t geometry[] = {qx, qy, qw, qh, sy, sh, radius,
                           (uint64_t)drawableSize.width, (uint64_t)drawableSize.height,
                           view.composableUsesMultisampling ? 4u : 1u};
    hash = CjguiEffectHashBytes(hash, geometry, sizeof(geometry));
    hash = CjguiEffectHashPaintEnvironment(hash, view.bounds.size, drawableSize,
                                           view.composableUsesMultisampling);
    float sigma[2] = {sigmaX, sigmaY};
    uint32_t support[2] = {haloX, haloY};
    hash = CjguiEffectHashBytes(hash, sigma, sizeof(sigma));
    hash = CjguiEffectHashBytes(hash, support, sizeof(support));
    double clear[] = {clearColor.red, clearColor.green, clearColor.blue, clearColor.alpha};
    hash = CjguiEffectHashBytes(hash, clear, sizeof(clear));
    double scaleX = drawableSize.width / MAX(1.0, view.bounds.size.width);
    double scaleY = drawableSize.height / MAX(1.0, view.bounds.size.height);
    // Use the encoder's actual float kernel support for dependency filtering.
    // Re-deriving it with double rounding can miss a halo-only painter.
    double sampleLeft = MAX(0.0, (double)qx - haloX) / scaleX;
    double sampleRight = MIN(drawableSize.width, (double)qx + qw + haloX) / scaleX;
    NSRect sample = NSMakeRect(sampleLeft, sy / scaleY, sampleRight - sampleLeft, sh / scaleY);
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = view.composableNodes;
    for (NSUInteger index = 0; index < groupIndex;) {
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        BOOL group = value.effectGroupPresent != 0;
        NSRect output = group
            ? CjguiEffectGroupOutputBounds(ctx, nodes, index, index + value.effectGroupSubtreeCount)
            : CjguiEffectNodeOutputBounds(ctx, node);
        NSUInteger next = group ? index + value.effectGroupSubtreeCount : index + 1;
        if (!NSIsEmptyRect(NSIntersectionRect(output, sample))) {
            hash = CjguiEffectHashBytes(hash, &index, sizeof(index));
            hash = CjguiEffectHashPaintNodeForSession(ctx, hash, node, value);
            if (group) hash = CjguiEffectHashString(hash, node.effectTarget.contentSignature);
        }
        index = next;
    }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)hash];
}

static BOOL CjguiEnsureBackdropPipelines(CJGuiInternalMetalView *view) {
    if (view.backdropHorizontalPipeline && view.backdropVerticalPipeline) return YES;
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "kernel void backdrop_horizontal(texture2d<float,access::read> src [[texture(0)]], texture2d<float,access::write> dst [[texture(1)]], constant uint *p [[buffer(0)]], constant float *w [[buffer(1)]], uint2 id [[thread_position_in_grid]]) { if(id.x>=p[2]||id.y>=p[5]) return; int x=int(p[0]+id.x), y=int(p[4]+id.y); float4 c=float4(0); for(int k=-int(p[8]);k<=int(p[8]);k++) c+=src.read(uint2(uint(clamp(x+k,0,int(p[6])-1)),uint(y)))*w[k+int(p[8])]; dst.write(c,id); }\n"
        "kernel void backdrop_vertical(texture2d<float,access::read> src [[texture(0)]], texture2d<float,access::write> dst [[texture(1)]], constant uint *p [[buffer(0)]], constant float *w [[buffer(1)]], uint2 id [[thread_position_in_grid]]) { if(id.x>=p[2]||id.y>=p[3]) return; int y=int(p[1]+id.y); float4 c=float4(0); for(int k=-int(p[8]);k<=int(p[8]);k++) { int sourceY=clamp(y+k,0,int(p[7])-1)-int(p[4]); c+=src.read(uint2(id.x,uint(sourceY)))*w[k+int(p[8])]; } dst.write(c,id); }\n";
    NSError *error = nil;
    id<MTLLibrary> library = [view.device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: backdrop metal library failed %@", error); return NO; }
    id<MTLFunction> horizontal = [library newFunctionWithName:@"backdrop_horizontal"];
    id<MTLFunction> vertical = [library newFunctionWithName:@"backdrop_vertical"];
    if (!horizontal || !vertical) return NO;
    view.backdropHorizontalPipeline = [view.device newComputePipelineStateWithFunction:horizontal error:&error];
    view.backdropVerticalPipeline = [view.device newComputePipelineStateWithFunction:vertical error:&error];
    if (!view.backdropHorizontalPipeline || !view.backdropVerticalPipeline) {
        NSLog(@"cjgui: backdrop compute pipeline failed %@", error);
        return NO;
    }
    return YES;
}

static void CjguiBackdropWeights(uint32_t kernelRadius, float sigma, float weights[97]) {
    float sum = 0.0f;
    for (uint32_t index = 0; index <= 2 * kernelRadius; index++) {
        int distance = (int)index - (int)kernelRadius;
        weights[index] = expf(-0.5f * (float)(distance * distance) / (sigma * sigma));
        sum += weights[index];
    }
    for (uint32_t index = 0; index <= 2 * kernelRadius; index++) weights[index] /= sum;
}

typedef struct CjguiInternalBackdropOutcome {
    uint32_t requestedRadiusPoints;
    uint32_t mode;
    uint32_t reason;
} CjguiInternalBackdropOutcome;

// Returns YES only after both blur passes were encoded. On failure the caller
// abandons this command buffer and submits a fresh, unblurred accepted frame;
// a partial target is never published as a cache hit.
static BOOL CjguiEncodeBackdrop(CJGuiInternalMetalView *view, id<MTLCommandBuffer> commandBuffer,
                                CGSize drawableSize, MTLClearColor clearColor,
                                NSMutableArray<CJGuiInternalComposableEffectTarget *> *scratch,
                                NSMutableArray<CJGuiInternalComposableEffectTarget *> *written,
                                CjguiInternalBackdropOutcome *outcome) {
    *outcome = (CjguiInternalBackdropOutcome){0, CJGUI_INTERNAL_BACKDROP_NONE,
                                              CJGUI_INTERNAL_BACKDROP_REASON_NOT_REQUESTED};
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = view.composableNodes;
    NSUInteger groupIndex = NSNotFound;
    for (NSUInteger i = 0; i < nodes.count; i++) {
        if (nodes[i].node.effectBackdropBlurRadiusPoints > 0) groupIndex = i;
        else nodes[i].backdropTarget = nil;
    }
    if (groupIndex == NSNotFound) return YES;
    CJGuiInternalComposableSceneNode *node = nodes[groupIndex];
    CjguiInternalRendererComposableNode value = node.node;
    outcome->requestedRadiusPoints = value.effectBackdropBlurRadiusPoints;
    outcome->mode = CJGUI_INTERNAL_BACKDROP_BLURRED;
    outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_NONE;
    node.backdropTarget = nil;
    if (clearColor.alpha < 1.0) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_NON_OPAQUE_CLEAR;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    NSRect bounds = NSIntersectionRect(CjguiComposableVisualNodeRect(node),
                                      CjguiComposableVisualClipBounds(node));
    uint32_t qx, qy, qw, qh;
    if (!CjguiEffectPixelBounds(bounds, view.bounds.size, drawableSize, &qx, &qy, &qw, &qh) || !qw || !qh) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_NONE;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_EMPTY_ROI;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    double scaleX = drawableSize.width / MAX(1.0, view.bounds.size.width);
    double scaleY = drawableSize.height / MAX(1.0, view.bounds.size.height);
    float sigmaX = (float)(value.effectBackdropBlurRadiusPoints * scaleX / 2.0);
    float sigmaY = (float)(value.effectBackdropBlurRadiusPoints * scaleY / 2.0);
    uint32_t haloX = (uint32_t)ceilf(3.0f * sigmaX), haloY = (uint32_t)ceilf(3.0f * sigmaY);
    if (!isfinite(sigmaX) || !isfinite(sigmaY) || sigmaX <= 0 || sigmaY <= 0 ||
        haloX > 48 || haloY > 48 || drawableSize.width > CjguiEffectTargetDimensionCapacity ||
        drawableSize.height > CjguiEffectTargetDimensionCapacity ||
        drawableSize.width * drawableSize.height > CjguiEffectTargetPixelCapacity) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_KERNEL_LIMIT;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    uint32_t sy = qy > haloY ? qy - haloY : 0;
    uint32_t ey = MIN((uint32_t)drawableSize.height, qy + qh + haloY);
    uint32_t sh = ey - sy;
    NSString *signature = CjguiBackdropSignature(view, groupIndex, qx, qy, qw, qh, sy, sh,
                                                 value.effectBackdropBlurRadiusPoints,
                                                 sigmaX, sigmaY, haloX, haloY, drawableSize, clearColor);
    CJGuiInternalComposableEffectTarget *old = view.backdropCache[@(value.nodeId)];
    if (old && old.gpuCompleted && !old.invalidatedByGpuFailure && !old.needsRedraw &&
        [old.contentSignature isEqualToString:signature]) {
        node.backdropTarget = old;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropCacheHitCount++;
#endif
        return YES;
    }
    uint64_t pixels = (uint64_t)drawableSize.width * (uint64_t)drawableSize.height;
    uint64_t replayBytes = pixels * (view.composableUsesMultisampling ? 20u : 4u);
    uint64_t pingBytes = (uint64_t)qw * sh * 8u;
    uint64_t resultBytes = (uint64_t)qw * qh * 4u;
    uint64_t liveBytes = CjguiEffectLiveTargetBytes(view);
    if (liveBytes > CjguiEffectTargetByteCapacity ||
        replayBytes > CjguiEffectTargetByteCapacity - liveBytes ||
        pingBytes > CjguiEffectTargetByteCapacity - liveBytes - replayBytes ||
        resultBytes > CjguiEffectTargetByteCapacity - liveBytes - replayBytes - pingBytes) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_RESOURCE_BUDGET;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    if (!CjguiEnsureBackdropPipelines(view)) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_PIPELINE_UNAVAILABLE;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:(NSUInteger)drawableSize.width height:(NSUInteger)drawableSize.height mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> replay = [view.device newTextureWithDescriptor:desc];
    id<MTLTexture> replayMSAA = nil;
    if (replay && view.composableUsesMultisampling) {
        desc.textureType = MTLTextureType2DMultisample;
        desc.sampleCount = 4;
        desc.usage = MTLTextureUsageRenderTarget;
        replayMSAA = [view.device newTextureWithDescriptor:desc];
    }
    desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
        width:qw height:sh mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> ping = [view.device newTextureWithDescriptor:desc];
    desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:qw height:qh mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead;
    id<MTLTexture> blurred = [view.device newTextureWithDescriptor:desc];
    if (!replay || (view.composableUsesMultisampling && !replayMSAA) || !ping || !blurred) {
        outcome->mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
        outcome->reason = CJGUI_INTERNAL_BACKDROP_REASON_ALLOCATION_FAILED;
#ifdef CJGUI_INTERNAL_TESTING
        view.testBackdropFallbackCount++;
#endif
        return YES;
    }
    CJGuiInternalComposableEffectTarget *replayOwner = [[CJGuiInternalComposableEffectTarget alloc] init];
    replayOwner.resolvedTexture = replay; replayOwner.multisampleTexture = replayMSAA;
    replayOwner.byteCount = replayBytes;
    CJGuiInternalComposableEffectTarget *pingOwner = [[CJGuiInternalComposableEffectTarget alloc] init];
    pingOwner.resolvedTexture = ping; pingOwner.byteCount = pingBytes;
    CJGuiInternalComposableEffectTarget *result = [[CJGuiInternalComposableEffectTarget alloc] init];
    result.resolvedTexture = blurred; result.byteCount = resultBytes;
    result.pixelX = qx; result.pixelY = qy; result.pixelWidth = qw; result.pixelHeight = qh;
    result.samplePixelX = qx > haloX ? qx - haloX : 0;
    result.samplePixelY = sy;
    result.samplePixelWidth = MIN((uint32_t)drawableSize.width, qx + qw + haloX) - result.samplePixelX;
    result.samplePixelHeight = sh;
    result.contentSignature = signature; result.needsRedraw = YES;
    [view.effectTargetLedger addObject:replayOwner];
    [view.effectTargetLedger addObject:pingOwner];
    [view.effectTargetLedger addObject:result];
    [scratch addObject:replayOwner]; [scratch addObject:pingOwner];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = replayMSAA ?: replay;
    pass.colorAttachments[0].resolveTexture = replayMSAA ? replay : nil;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = replayMSAA ? MTLStoreActionMultisampleResolve : MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = clearColor;
    id<MTLRenderCommandEncoder> prefix = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!prefix) return NO;
    BOOL prefixEncoded = CjguiEncodeComposableNodesRange(view, prefix, drawableSize, 0, 0,
        (uint32_t)drawableSize.width, (uint32_t)drawableSize.height, 0, groupIndex, NSUIntegerMax);
    [prefix endEncoding];
    if (!prefixEncoded) return NO;
#ifdef CJGUI_INTERNAL_TESTING
    view.testBackdropPrefixPassCount++;
#endif
    uint32_t params[9] = {qx, qy, qw, qh, sy, sh, (uint32_t)drawableSize.width,
                          (uint32_t)drawableSize.height, haloX};
    float weights[97] = {0};
    CjguiBackdropWeights(haloX, sigmaX, weights);
    id<MTLComputeCommandEncoder> compute = [commandBuffer computeCommandEncoder];
    if (!compute) return NO;
    [compute setComputePipelineState:view.backdropHorizontalPipeline];
    [compute setTexture:replay atIndex:0]; [compute setTexture:ping atIndex:1];
    [compute setBytes:params length:sizeof(params) atIndex:0];
    [compute setBytes:weights length:(2 * haloX + 1) * sizeof(float) atIndex:1];
    [compute dispatchThreads:MTLSizeMake(qw, sh, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
    [compute endEncoding];
#ifdef CJGUI_INTERNAL_TESTING
    view.testBackdropHorizontalPassCount++;
#endif
    params[8] = haloY;
    CjguiBackdropWeights(haloY, sigmaY, weights);
    compute = [commandBuffer computeCommandEncoder];
    if (!compute) return NO;
    [compute setComputePipelineState:view.backdropVerticalPipeline];
    [compute setTexture:ping atIndex:0]; [compute setTexture:blurred atIndex:1];
    [compute setBytes:params length:sizeof(params) atIndex:0];
    [compute setBytes:weights length:(2 * haloY + 1) * sizeof(float) atIndex:1];
    [compute dispatchThreads:MTLSizeMake(qw, qh, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
    [compute endEncoding];
#ifdef CJGUI_INTERNAL_TESTING
    view.testBackdropVerticalPassCount++;
#endif
    node.backdropTarget = result;
    [written addObject:result];
    (void)CjguiEffectLiveTargetBytes(view);
    return YES;
}

static void CjguiPublishAcceptedEffectCache(CJGuiInternalMetalView *view) {
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *accepted = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *backdrops = [NSMutableDictionary dictionary];
    for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
        if (node.node.effectGroupPresent && node.effectTarget)
            accepted[@(node.node.nodeId)] = node.effectTarget;
        if (node.node.effectBackdropBlurRadiusPoints > 0 && node.backdropTarget)
            backdrops[@(node.node.nodeId)] = node.backdropTarget;
    }
    view.effectGroupCache = accepted;
    view.backdropCache = backdrops;
    (void)CjguiEffectLiveTargetBytes(view);
}

static void CjguiReleaseFailedCandidateEffectTargets(CJGuiInternalSession *ctx) {
    if (!ctx) return;
    NSSet<CJGuiInternalComposableSceneNode *> *accepted = [NSSet setWithArray:ctx.composableNodes ?: @[]];
    for (CJGuiInternalComposableSceneNode *node in ctx.stagedComposableNodes) {
        // COW may have reused the exact accepted node object. Clearing its
        // target would mutate the old scene, so release only candidate copies.
        if (![accepted containsObject:node]) {
            node.effectTarget = nil;
            node.backdropTarget = nil;
        }
    }
    (void)CjguiEffectLiveTargetBytes(ctx.view);
}

static NSRect CjguiComposableRect(CJGuiInternalComposableSceneNode *node, NSView *view) {
    (void)view;
    // The composable overlay is flipped, as is the Cangjie layout space: both
    // start at the window's top-left.  Do not invert here; doing so made text,
    // hit testing and AX frames disagree with the Metal scene.
    return CjguiComposableVisualNodeRect(node);
}

static NSRect CjguiComposableClipConstraintRect(CJGuiInternalComposableSceneNode *node, uint32_t index) {
    CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
    CjguiComposableVisualClipConstraintAt(node, index, &x, &y, &width, &height, &radius);
    return NSMakeRect(x, y, MAX(0.0, width), MAX(0.0, height));
}

// The layout projection also supplies this rectangle intersection for cheap
// culling and AX bounds.  It is never used as the final rounded clip: every
// draw and hit test below evaluates the complete ancestor chain.
static NSRect CjguiComposableClipBounds(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableVisualClipBounds(node);
}

// Scene geometry is expressed in the overlay's flipped coordinate space.  A
// rounded inherited clip must therefore have the same meaning for Metal,
// TextKit's remaining multiline path, and pointer routing.  A decoration
// radius alone is not consulted here: only the resolved clip radius controls
// whether children may draw or receive an event.
static BOOL CjguiPointInRoundedRect(NSPoint point, NSRect rect, CGFloat requestedRadius) {
    if (!NSPointInRect(point, rect)) return NO;
    CGFloat radius = MIN(MAX(0.0, requestedRadius), MIN(NSWidth(rect), NSHeight(rect)) / 2.0);
    if (radius <= 0.0) return YES;
    CGFloat minX = NSMinX(rect), maxX = NSMaxX(rect);
    CGFloat minY = NSMinY(rect), maxY = NSMaxY(rect);
    CGFloat centreX = point.x < minX + radius ? minX + radius :
                      (point.x > maxX - radius ? maxX - radius : point.x);
    CGFloat centreY = point.y < minY + radius ? minY + radius :
                      (point.y > maxY - radius ? maxY - radius : point.y);
    CGFloat dx = point.x - centreX, dy = point.y - centreY;
    return dx * dx + dy * dy <= radius * radius;
}

static BOOL CjguiPointInComposableNodeClip(NSPoint point, CJGuiInternalComposableSceneNode *node, NSView *view) {
    (void)view;
    return node && CjguiComposablePointInClipChain(point.x, point.y, node);
}

static BOOL CjguiComposableVectorPointInSimplePolygon(CjguiInternalComposableVectorPoint point,
                                                      const CjguiInternalComposableVectorPoint *points,
                                                      uint32_t pointCount) {
    if (!points || pointCount < 3) return NO;
    BOOL inside = NO;
    for (uint32_t index = 0, previous = pointCount - 1; index < pointCount; previous = index++) {
        CjguiInternalComposableVectorPoint start = points[previous];
        CjguiInternalComposableVectorPoint end = points[index];
        if (fabs(CjguiComposableVectorCross(start, end, point)) <= CjguiComposableVectorEpsilon &&
            CjguiComposableVectorBetween(point.x, start.x, end.x) &&
            CjguiComposableVectorBetween(point.y, start.y, end.y)) return YES;
        BOOL crosses = ((start.y > point.y) != (end.y > point.y));
        if (crosses && point.x < (end.x - start.x) * (point.y - start.y) / (end.y - start.y) + start.x) {
            inside = !inside;
        }
    }
    return inside;
}

static BOOL CjguiComposableVectorPointNearSegment(CjguiInternalComposableVectorPoint point,
                                                  CjguiInternalComposableVectorPoint start,
                                                  CjguiInternalComposableVectorPoint end,
                                                  double halfWidth, uint32_t cap,
                                                  BOOL startCap, BOOL endCap) {
    if (halfWidth <= 0.0) return NO;
    CjguiInternalComposableVectorPoint direction = {0};
    if (!CjguiComposableVectorUnitDirection(start, end, &direction)) return NO;
    CjguiInternalComposableVectorPoint delta = CjguiComposableVectorSubtract(point, start);
    double length = CjguiComposableVectorLength(CjguiComposableVectorSubtract(end, start));
    double along = delta.x * direction.x + delta.y * direction.y;
    double across = fabs(delta.x * -direction.y + delta.y * direction.x);
    if (along >= 0.0 && along <= length && across <= halfWidth) return YES;
    if (cap == CJGUI_INTERNAL_VECTOR_CAP_SQUARE) {
        if (startCap && along >= -halfWidth && along < 0.0 && across <= halfWidth) return YES;
        if (endCap && along > length && along <= length + halfWidth && across <= halfWidth) return YES;
    }
    if (cap == CJGUI_INTERNAL_VECTOR_CAP_ROUND) {
        if (startCap && along < 0.0 && CjguiComposableVectorLength(delta) <= halfWidth) return YES;
        CjguiInternalComposableVectorPoint endDelta = CjguiComposableVectorSubtract(point, end);
        if (endCap && along > length && CjguiComposableVectorLength(endDelta) <= halfWidth) return YES;
    }
    return NO;
}

static BOOL CjguiComposableVectorContainsPoint(CJGuiInternalComposableSceneNode *node, NSPoint point) {
    if (!node || !node.hasVectorGeometry) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    CjguiInternalComposableVectorGeometry geometry = node.vectorGeometry;
    if (value.width <= 0 || value.height <= 0 || geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0) return NO;
    CjguiInternalComposableVectorPoint local = CjguiComposableVectorPoint(
        ((double)point.x - ((double)value.x + node.geometry.translateX)) * geometry.viewBoxWidth / (double)value.width,
        ((double)point.y - ((double)value.y + node.geometry.translateY)) * geometry.viewBoxHeight / (double)value.height);
    BOOL fillVisible = geometry.fillAlpha > 0.0;
    BOOL strokeVisible = geometry.strokeAlpha > 0.0 && geometry.strokeWidth > 0.0;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_ELLIPSE) {
        double normalizedX = (local.x - geometry.center.x) / geometry.radiusX;
        double normalizedY = (local.y - geometry.center.y) / geometry.radiusY;
        double normalizedDistance = normalizedX * normalizedX + normalizedY * normalizedY;
        if (fillVisible && normalizedDistance <= 1.0) return YES;
        if (strokeVisible) {
            double radial = sqrt(MAX(0.0, normalizedDistance));
            return fabs(radial - 1.0) * MIN(geometry.radiusX, geometry.radiusY) <= geometry.strokeWidth / 2.0;
        }
        return NO;
    }
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON && fillVisible &&
        CjguiComposableVectorPointInSimplePolygon(local, geometry.points, geometry.pointCount)) return YES;
    if (!strokeVisible || geometry.pointCount < 2) return NO;
    double halfWidth = geometry.strokeWidth / 2.0;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON) {
        for (uint32_t index = 0; index < geometry.pointCount; index++) {
            uint32_t next = index + 1 == geometry.pointCount ? 0 : index + 1;
            if (CjguiComposableVectorPointNearSegment(local, geometry.points[index], geometry.points[next],
                                                       halfWidth, CJGUI_INTERNAL_VECTOR_CAP_BUTT, NO, NO)) return YES;
        }
        return NO;
    }
    for (uint32_t index = 0; index + 1 < geometry.pointCount; index++) {
        if (CjguiComposableVectorPointNearSegment(local, geometry.points[index], geometry.points[index + 1], halfWidth,
                                                   geometry.cap, index == 0, index + 2 == geometry.pointCount)) return YES;
    }
    return NO;
}
