// A focused multiline node can expose new cells at the very scene acceptance
// that moves its geometry. Prepare those cells from the current native input
// body before commit; accepting first and then failing the active refresh
// would leave a newly visible strip unpainted. The candidate owns only new
// textures and shares matching immutable cells with the accepted scene.
static BOOL CjguiStagedFocusedMultilineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale) {
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node)) return NO;
    NSRect coverage = CjguiComposableTextTextureRectForNode(node);
    if (NSIsEmptyRect(coverage)) return node.textTextureByteCount > 0;
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0) return YES; // prepare reports the budget failure
    NSString *key = [ctx.composableSceneOverlay activeMultilineTileKeyForNode:node scale:scale];
    NSPoint origin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    return !CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scale) ||
        !NSEqualPoints(node.textTileLayoutOrigin, origin);
}

static CjguiInternalRendererStatus CjguiPrepareStagedFocusedMultilineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes) {
    if (outFreshBytes) *outFreshBytes = 0;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !node || !CjguiStagedNodeIsFocusedInput(ctx, node))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSRect coverage = CjguiComposableTextTextureRectForNode(node);
    if (NSIsEmptyRect(coverage)) {
        CjguiReleaseComposableTextResource(node);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *key = [overlay activeMultilineTileKeyForNode:node scale:scale];
    if (getenv("CJGUI_TEXT_PREPARE_TRACE")) {
        fprintf(stderr, "CJGUI_ACTIVE_PREPARE node=%llu body=%llu attributed=%llu "
            "layout_hash=%lu runs_hash=%lu scroll=%.3f key_same=%d key_len=%lu old_len=%lu\n",
            (unsigned long long)node.node.nodeId,
            (unsigned long long)overlay.activeTextBodyGeneration,
            (unsigned long long)overlay.activeTextAttributedGeneration,
            (unsigned long)overlay.activeTextLayoutSignature.hash,
            (unsigned long)[overlay activeTextRunsSignatureForNode:node].hash,
            [overlay multilineScrollOffsetForNode:node],
            [node.textTextureCacheKey isEqualToString:key], (unsigned long)key.length,
            (unsigned long)node.textTextureCacheKey.length);
    }
    uint64_t freshBytes = CjguiComposableFreshTextTileBytes(node, key, tiles, scale);
    if (freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - alreadyFreshBytes ||
        !CjguiComposableTextTextureFitsSceneBudget(ctx, ctx.composableNodes,
            ctx.composableNodes.count > node.index ? ctx.composableNodes[node.index] : nil,
            plannedBytes, plannedBytes - freshBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.forcedComposableTextPreparationFailures > 0) {
        ctx.forcedComposableTextPreparationFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    NSMutableArray<id<MTLTexture>> *prepared = [NSMutableArray arrayWithCapacity:tiles.count];
    uint64_t actualBytes = 0;
    for (NSValue *tile in tiles) {
        id<MTLTexture> retained = CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale);
        uint64_t tileBytes = 0;
        id<MTLTexture> texture = retained ?: [overlay rasterizeMultilineNode:node active:YES sourceLayout:nil scale:scale
            tileRect:tile.rectValue outByteCount:&tileBytes outTextureRect:NULL
#ifdef CJGUI_INTERNAL_TESTING
            reason:CjguiInternalTextWorkReasonProjectionGeometry
#endif
            ];
        if (!texture) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [prepared addObject:texture];
        actualBytes += retained ? (uint64_t)retained.width * (uint64_t)retained.height * 4u : tileBytes;
    }
    if (actualBytes != plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    node.textTexture = prepared.count == 1 ? prepared.firstObject : nil;
    node.textTileTextures = prepared.count > 1 ? [prepared copy] : nil;
    node.textTileRects = prepared.count > 1 ? tiles : nil;
    node.textTextureRect = prepared.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    node.textTextureByteCount = actualBytes;
    node.textTextureCacheKey = key;
    if (outFreshBytes) *outFreshBytes = freshBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL CjguiStagedFocusedSingleLineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale) {
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node)) return NO;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *activeValue = [overlay.inputProxy.string copy] ?: @"";
    NSString *displayText = CjguiComposableGpuTextValueWithActiveValue(node, activeValue);
    NSString *runs = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
    if (![node.styleRunsSignature isEqualToString:runs]) return YES;
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(coverage)) return node.textTextureByteCount > 0;
    uint64_t bytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &bytes);
    if (tiles.count == 0 || bytes == 0) return YES;
    NSString *key = CjguiComposableTextTextureKey(node, scale, scale, displayText, coverage);
    return !CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scale) ||
        !NSEqualPoints(node.textTileLayoutOrigin,NSMakePoint((CGFloat)node.node.x,(CGFloat)node.node.y));
}

static CjguiInternalRendererStatus CjguiPrepareStagedFocusedSingleLineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes) {
    if (outFreshBytes) *outFreshBytes = 0;
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *activeValue = [overlay.inputProxy.string copy] ?: @"";
    NSString *displayText = CjguiComposableGpuTextValueWithActiveValue(node, activeValue);
    node.styleRunsSignature = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(coverage)) {
        CjguiReleaseComposableTextResource(node);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *key = CjguiComposableTextTextureKey(node, scale, scale, displayText, coverage);
    if (CjguiComposableTextTilesAlreadyCovered(node,key,tiles,scale)) {
        // Caller already COW-cloned a shared accepted node before entering.
        // Adopt only placement; no raster, allocation or credential rewrite.
        CjguiAdoptComposableTextTilePlacement(node,tiles);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t freshBytes = CjguiComposableFreshTextTileBytes(node, key, tiles, scale);
    if (retainedAcceptedBytes > CjguiComposableTextTextureByteCapacity ||
        alreadyFreshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes ||
        freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - alreadyFreshBytes ||
        !CjguiComposableTextTextureFitsSceneBudget(ctx, ctx.composableNodes,
            ctx.composableNodes.count > node.index ? ctx.composableNodes[node.index] : nil,
            plannedBytes, plannedBytes - freshBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.forcedComposableTextPreparationFailures > 0) {
        ctx.forcedComposableTextPreparationFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    if (!CjguiComposableTextTexture(ctx.view, node, scale, scale, displayText
#ifdef CJGUI_INTERNAL_TESTING
            , CjguiInternalTextWorkReasonProjectionGeometry
#endif
            )) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (node.textTextureByteCount != plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (outFreshBytes) *outFreshBytes = freshBytes;
    if (ctx.composableTextLayoutPreparationCount < UINT64_MAX)
        ctx.composableTextLayoutPreparationCount += 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Developer-only paint sits above both the Metal surface and AppKit's
// multiline text. It is absent from scene nodes, hit/AX routing, effect
// replay and backdrop sampling. It stores no application/controller object.
@interface CJGuiInternalDiagnosticOverlay : NSView
@property(nonatomic, weak) CJGuiInternalSession *session;
@property(nonatomic, assign) uint32_t flags;
@property(nonatomic, assign) uint64_t selectedNodeId;
@property(nonatomic, assign) BOOL hasSelection;
@property(nonatomic, assign) uint64_t drawCount;
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session;
@end

@implementation CJGuiInternalDiagnosticOverlay
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    self = [super initWithFrame:frame];
    if (self) {
        self.session = session;
        self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        self.hidden = YES;
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (BOOL)isAccessibilityElement { return NO; }
- (NSArray *)accessibilityChildren { return @[]; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CJGuiInternalSession *ctx = self.session;
    if (!ctx || ctx.destroyed || !self.flags || !ctx.composableSceneOverlay) return;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.composableSceneOverlay.nodes;
    NSRect viewport = self.bounds;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(viewport);
    NSUInteger drawn = 0;
    for (NSUInteger index = 0; index < nodes.count && drawn < 256; index++) {
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        NSRect layout = CjguiComposableVisualNodeRect(node);
        NSRect output = value.effectGroupPresent
            ? CjguiEffectGroupOutputBounds(ctx, nodes, index,
                MIN(nodes.count, index + value.effectGroupSubtreeCount))
            : CjguiEffectNodeOutputBounds(ctx, node);
        if (NSIsEmptyRect(NSIntersectionRect(layout, viewport)) &&
            NSIsEmptyRect(NSIntersectionRect(output, viewport))) continue;
        drawn++;
        if ((self.flags & 1u) && !NSIsEmptyRect(layout)) {
            [[NSColor colorWithSRGBRed:0.12 green:0.62 blue:1.0 alpha:0.90] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:layout];
            path.lineWidth = 1.0; [path stroke];
        }
        if (self.flags & 2u) {
            [[NSColor colorWithSRGBRed:0.12 green:0.95 blue:0.48 alpha:0.88] setStroke];
            uint32_t count = CjguiComposableClipConstraintCount(value);
            for (uint32_t clip = 0; clip < count; clip++) {
                CGFloat x, y, width, height, radius;
                CjguiComposableVisualClipConstraintAt(node, clip, &x, &y, &width, &height, &radius);
                if (width <= 0 || height <= 0) continue;
                NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, width, height)
                                                              xRadius:radius yRadius:radius];
                path.lineWidth = 1.0; [path stroke];
            }
        }
        if ((self.flags & 4u) && !NSIsEmptyRect(output)) {
            [[NSColor colorWithSRGBRed:1.0 green:0.65 blue:0.08 alpha:0.95] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:output];
            path.lineWidth = 1.0; [path stroke];
        }
        CJGuiInternalComposableEffectTarget *backdrop = node.backdropTarget;
        if ((self.flags & 8u) && backdrop && backdrop.samplePixelWidth && backdrop.samplePixelHeight &&
            ctx.effectSubmittedSceneVersion == ctx.composableSceneVersion &&
            ctx.effectSubmittedFrameIndex == ctx.view.frameIndex &&
            ctx.effectMode == CJGUI_INTERNAL_BACKDROP_BLURRED &&
            ctx.view.lastSubmittedDrawableSize.width > 0 && ctx.view.lastSubmittedDrawableSize.height > 0) {
            CGFloat sx = ctx.view.lastSubmittedPointSize.width / ctx.view.lastSubmittedDrawableSize.width;
            CGFloat sy = ctx.view.lastSubmittedPointSize.height / ctx.view.lastSubmittedDrawableSize.height;
            NSRect sample = NSMakeRect(backdrop.samplePixelX * sx, backdrop.samplePixelY * sy,
                                       backdrop.samplePixelWidth * sx, backdrop.samplePixelHeight * sy);
            [[NSColor colorWithSRGBRed:0.80 green:0.38 blue:1.0 alpha:0.95] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:sample];
            path.lineWidth = 1.0; [path stroke];
        }
        if (self.hasSelection && value.nodeId == self.selectedNodeId && !NSIsEmptyRect(layout)) {
            [[NSColor colorWithSRGBRed:1.0 green:0.12 blue:0.72 alpha:1.0] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:NSInsetRect(layout, -2.0, -2.0)];
            path.lineWidth = 2.0; [path stroke];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    self.drawCount += 1;
}
@end
