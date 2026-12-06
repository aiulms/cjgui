// A warm static tile can be recognized twice before the same candidate
// reaches the screen. The first check proves that the private node already
// holds complete pixels for its current declarations and detached TextKit
// layout. Carry that fact only to this preparation's own commit.
@interface CjguiPreparedStaticRasterValidation : NSObject {
@public
    CjguiInternalRendererComposableNode declaration;
    CjguiInternalRendererComposableGeometry geometry;
}
@property(nonatomic, assign) uint64_t preparation;
@property(nonatomic, assign) uint64_t generation;
@property(nonatomic, assign) uint64_t scene;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *layout;
@property(nonatomic, strong) CjguiTextRasterSourceCredential *source;
@property(nonatomic, copy) NSString *styleRuns;
@property(nonatomic, copy) NSString *textureKey;
@property(nonatomic, assign) uint64_t plannedBytes;
@end
@implementation CjguiPreparedStaticRasterValidation
@end

static BOOL CjguiUsePreparedStaticRasterValidation(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_PREPARED_STATIC_RASTER_VALIDATION");
        enabled = !setting || strcmp(setting, "0") != 0;
    });
    return enabled;
}

static void CjguiRememberPreparedStaticRaster(CjguiComposablePreparation *p,
    CJGuiInternalComposableSceneNode *node, CjguiTextRasterSourceCredential *source,
    NSString *textureKey, uint64_t plannedBytes) {
    CjguiPreparedTextNodeLayout *layout = node.preparedTextLayout;
    // Paint overlays may borrow a layout with scoped temporary attributes.
    // A live or paint-overlaid TextKit graph still uses the full check.
    if (!CjguiUsePreparedStaticRasterValidation() || !source ||
        !CjguiComposableHasImmutableTextPixels(node.node.nodeKind) ||
        !layout || layout.paintOverlay || layout.layoutManager.delegate ||
        layout.storage.delegate) return;
    for (NSDictionary *run in source.temporaryAttributeRuns)
        if ([run[@"attributes"] count]) return;
    CjguiPreparedStaticRasterValidation *validation = [CjguiPreparedStaticRasterValidation new];
    validation->declaration = node.node;
    validation->geometry = node.geometry;
    validation.preparation = p.preparationId;
    validation.generation = p.sessionGeneration;
    validation.scene = p.projectionVersion;
    validation.layout = layout;
    validation.source = source;
    validation.styleRuns = node.styleRunsSignature;
    validation.textureKey = textureKey;
    validation.plannedBytes = plannedBytes;
    node.preparedStaticRasterValidation = validation;
}

static BOOL CjguiReadStaticRasterAttributesMatch(CjguiPreparedTextNodeLayout *layout,
    CjguiTextRasterSourceCredential *source) {
    NSTextStorage *storage = layout.storage;
    NSLayoutManager *manager = layout.layoutManager;
    NSTextContainer *container = layout.container;
    NSDictionary *frozen = source.layoutDescription;
    if (!storage || !manager || !container || ![storage.string isEqualToString:source.body] ||
        [frozen[@"container"] unsignedLongLongValue] != (uintptr_t)(__bridge void *)container ||
        !NSEqualSizes(container.containerSize,[frozen[@"container_size"] sizeValue]) ||
        !NSEqualRects(layout.textRect,[frozen[@"text_rect"] rectValue]) ||
        container.lineBreakMode != [frozen[@"container_line_break"] integerValue] ||
        container.lineFragmentPadding != [frozen[@"container_padding"] doubleValue] ||
        container.maximumNumberOfLines != [frozen[@"container_max_lines"] unsignedIntegerValue] ||
        container.widthTracksTextView != [frozen[@"container_tracks_width"] boolValue] ||
        container.heightTracksTextView != [frozen[@"container_tracks_height"] boolValue] ||
        manager.allowsNonContiguousLayout != [frozen[@"lm_noncontiguous"] boolValue] ||
        manager.backgroundLayoutEnabled != [frozen[@"lm_background"] boolValue] ||
        manager.usesFontLeading != [frozen[@"lm_font_leading"] boolValue] ||
        manager.showsInvisibleCharacters != [frozen[@"lm_invisible"] boolValue] ||
        manager.showsControlCharacters != [frozen[@"lm_controls"] boolValue]) return NO;
    return CjguiFrozenRasterAttributesMatch(storage,manager,source);
}

static BOOL CjguiPreparedStaticRasterMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CjguiPreparedStaticRasterValidation *validation,
    CGFloat scale, NSString *text, NSRect coverage, NSArray<NSValue *> *tiles, NSString *appearanceName) {
    if (!validation) return NO;
    CjguiPreparedFrameResourceProof *proof = ctx.stagedFrameResourceProof;
    CjguiPreparedTextNodeLayout *layout = node.preparedTextLayout;
    CjguiTextRasterSourceCredential *source = validation.source;
    if (!proof || proof.preparationId != validation.preparation ||
        proof.sessionGeneration != validation.generation ||
        proof.sceneVersion != validation.scene ||
        ctx.stagedComposableSceneVersion != validation.scene ||
        layout != validation.layout || layout.paintOverlay ||
        layout.contentAlignX != node.node.contentAlignX || layout.contentAlignY != node.node.contentAlignY ||
        layout.layoutManager.delegate || layout.storage.delegate ||
        node.textTextureSourceCredential != source || scale != source.scale ||
        ![node.styleRunsSignature isEqualToString:validation.styleRuns] ||
        ![text isEqualToString:source.body] ||
        ![appearanceName isEqualToString:source.layoutDescription[@"appearance"]] ||
        !NSEqualRects(coverage,source.coverage) || ![tiles isEqualToArray:source.tiles] ||
        CjguiStagedNodeIsFocusedInput(ctx,node)) return NO;
    CjguiInternalRendererComposableNode declaration = node.node;
    CjguiInternalRendererComposableGeometry geometry = node.geometry;
    return memcmp(&declaration,&validation->declaration,sizeof(declaration)) == 0 &&
        memcmp(&geometry,&validation->geometry,sizeof(geometry)) == 0 &&
        CjguiReadStaticRasterAttributesMatch(layout,source);
}

static NSMutableDictionary<NSNumber *, id> *CjguiIndexAcceptedTextNodes(NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    NSMutableDictionary<NSNumber *, id> *byId = [NSMutableDictionary dictionaryWithCapacity:nodes.count];
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (!node.node.nodeId) continue;
        NSNumber *key = @(node.node.nodeId);
        byId[key] = byId[key] ? NSNull.null : node;
    }
    return byId;
}

static CJGuiInternalComposableSceneNode *CjguiAcceptedTextNode(NSArray<CJGuiInternalComposableSceneNode *> *nodes,
    CJGuiInternalComposableSceneNode *candidate, NSUInteger index, NSMutableDictionary<NSNumber *, id> *__strong *byId) {
    CJGuiInternalComposableSceneNode *slot = index < nodes.count ? nodes[index] : nil;
    if (slot && slot.node.nodeId == candidate.node.nodeId) return slot;
    if (!nodes.count || !candidate.node.nodeId) return nil;
    if (!*byId) *byId = CjguiIndexAcceptedTextNodes(nodes);
    id matched = (*byId)[@(candidate.node.nodeId)];
    return matched == NSNull.null ? nil : matched;
}

// A private candidate can have moved to a new slot without
// changing its raster declaration. The accepted plan already owns the exact
// bounds and tile set. Recheck its detached layout and appearance before
// transferring just the text resources to the private node.
static BOOL CjguiReuseAcceptedTextPlan(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CJGuiInternalComposableSceneNode *live,
    CGFloat scale, NSString *text, NSRect coverage, NSString *appearance) {
    if (!live || node == live || node.node.nodeId == 0 ||
        node.node.resourceId != live.node.resourceId || node.node.nodeKind != live.node.nodeKind ||
        CjguiStagedNodeIsFocusedInput(ctx, node) || CjguiStagedNodeIsFocusedInput(ctx, live)) return NO;
    uint32_t kind = node.node.nodeKind;
    if (!CjguiComposableHasImmutableTextPixels(kind) &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) return NO;
    CjguiTextRasterSourceCredential *source = live.textTextureSourceCredential;
    CjguiPreparedTextNodeLayout *layout = live.preparedTextLayout;
    if (!source || !layout || layout.paintOverlay || layout.layoutManager.delegate ||
        layout.storage.delegate || scale != source.scale || ![text isEqualToString:source.body] ||
        ![(node.styleRunsSignature ?: @"") isEqualToString:(live.styleRunsSignature ?: @"")] ||
        ![appearance isEqualToString:source.layoutDescription[@"appearance"]] ||
        !NSEqualRects(coverage, source.coverage) || live.textTextureByteCount == 0) return NO;
    // The credential still describes the candidate's exact placement. Paint
    // metadata and AX state are applied after glyph rasterization and can
    // change without changing these inputs.
    CjguiInternalRendererComposableNode a = node.node, b = live.node;
    if (a.x != b.x || a.y != b.y || a.width != b.width || a.height != b.height ||
        a.clipX != b.clipX || a.clipY != b.clipY || a.clipWidth != b.clipWidth || a.clipHeight != b.clipHeight ||
        node.geometry.translateX != live.geometry.translateX || node.geometry.translateY != live.geometry.translateY ||
        a.fontFamily != b.fontFamily || a.fontFamily >= 4 || a.fontWeight != b.fontWeight ||
        a.fontSize != b.fontSize || a.letterSpacing != b.letterSpacing ||
        a.lineHeightPoints != b.lineHeightPoints || a.textMaxLines != b.textMaxLines ||
        a.textOverflow != b.textOverflow || a.contentAlignX != b.contentAlignX || a.contentAlignY != b.contentAlignY ||
        a.textRed != b.textRed || a.textGreen != b.textGreen || a.textBlue != b.textBlue ||
        !NSEqualPoints(source.origin, NSMakePoint(a.x, a.y)) ||
        [source.layoutDescription[@"translate_x"] doubleValue] != node.geometry.translateX ||
        [source.layoutDescription[@"translate_y"] doubleValue] != node.geometry.translateY ||
        [source.layoutDescription[@"clip_x"] longLongValue] != a.clipX ||
        [source.layoutDescription[@"clip_y"] longLongValue] != a.clipY ||
        [source.layoutDescription[@"clip_width"] longLongValue] != a.clipWidth ||
        [source.layoutDescription[@"clip_height"] longLongValue] != a.clipHeight ||
        !NSEqualRects(layout.textRect, CjguiComposableContentTextRect(node)) ||
        !CjguiReadStaticRasterAttributesMatch(layout, source) ||
        !CjguiComposableTextTilesAlreadyCovered(live, live.textTextureCacheKey, source.tiles, scale)) return NO;
    node.preparedTextLayout = layout;
    node.textTexture = live.textTexture;
    node.textTileTextures = live.textTileTextures;
    node.textVisibilityRasterLayout = live.textVisibilityRasterLayout;
    node.readonlyTextPaintFacts = live.readonlyTextPaintFacts;
    node.textTextureCacheKey = live.textTextureCacheKey;
    node.textTextureByteCount = live.textTextureByteCount;
    CjguiAdoptRetainedTextRasterSource(node, source, source.tiles);
    return YES;
}

static CjguiInternalRendererStatus CjguiAdvanceComposablePreparationUnit(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *p) {
    if (p.ready) return CJGUI_INTERNAL_RENDERER_OK;
    if (p.filled.count != p.nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (p.nodeCursor >= p.nodes.count) { p.ready = YES; return CJGUI_INTERNAL_RENDERER_OK; }
    CJGuiInternalComposableSceneNode *node = p.nodes[p.nodeCursor];
    if (p.phase == 0) {
        if (node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) {
            if (![p.declaredImages containsIndex:p.nodeCursor]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            NSString *key=nil;uint32_t state=0;
            id<MTLTexture> texture=CjguiComposableImageTexture(ctx,p.sessionToken,node.imageResourcePath,
                node.imageResourceId,node.imageResourceVersion,nil,&key,&state);
            if (state==CjguiComposableImageResourceLoading || state==CjguiComposableImageResourceBusy)
                return CJGUI_INTERNAL_RENDERER_OK;
            if (texture) {node.imageTexture=texture;node.imageTextureContentKey=key ?: @"";}
            // Failed/empty ordinary assets preserve the established placeholder
            // contract. They cannot leave an action permanently pending.
            CjguiReleaseComposableTextResource(node);node.preparedTextLayout=nil;
            p.nodeCursor++;return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSString *desiredRuns = p.runs[@(node.node.nodeId)] ?: @"";
        if (CjguiStagedNodeIsFocusedInput(ctx, node)) {
            const char *refusal=CjguiPreparationActiveNodeReuseRefusal(ctx,node,desiredRuns,p.scale);
            if(refusal)return CjguiPreparationUnsupported(ctx,p,node,refusal);
            // This is the SAME actual live source and coverage, never a
            // texture transferred from another view/container/layout graph.
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        CjguiClearComposableTextDecorations(node);
        node.styleRunsSignature = desiredRuns;
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) {
            CjguiReleaseComposableTextResource(node); node.preparedTextLayout = nil;
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSString *text = CjguiComposableGpuTextValue(node);
        CjguiPreparedTextNodeLayout *geometryReuse=CjguiReusableReadonlyGeometry(node,text,p.scale);
        BOOL longColdText = !geometryReuse && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            text.length >= 1024;
        if (longColdText && !CjguiTextPreparationExtentMemoMatches(node, text)) {
            BOOL handled = NO;
            CjguiInternalRendererStatus workerStatus = CjguiStartOrAdoptColdTextLayout(
                ctx, p, node, text, desiredRuns, &handled);
            if (handled) return workerStatus;
        }
        NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, text);
        if (!text.length || node.node.textAlpha <= 0.0 || NSIsEmptyRect(coverage)) {
            CjguiReleaseComposableTextResource(node);
            if (!text.length && CjguiComposableEmptyTextLayoutRect(node, NULL))
                node.preparedTextLayout = CjguiPrepareTextNodeLayout(node, @"", p.scale, nil, ctx);
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        // The original renderer accepts a nonempty semantic text node whose
        // inset has no preparable geometry. Keep that original path intact;
        // only this known geometry is unsupported by the private TextKit
        // preparation. A nil layout with drawable geometry remains an error.
        if (!CjguiComposableEmptyTextLayoutRect(node, NULL))
            return CjguiPreparationUnsupported(ctx,p,node,"empty_layout_geometry");
        if (node.textTextureSourceCredential && CjguiUsePreparedStaticRasterValidation() &&
            CjguiComposableHasImmutableTextPixels(node.node.nodeKind)) {
            NSMutableDictionary<NSNumber *, id> *byId = p.acceptedTextNodesById;
            CJGuiInternalComposableSceneNode *live = CjguiAcceptedTextNode(ctx.composableNodes, node, p.nodeCursor, &byId);
            p.acceptedTextNodesById = byId;
            if (node.textTextureSourceCredential == live.textTextureSourceCredential &&
                CjguiReuseAcceptedTextPlan(ctx, node, live, p.scale, text, coverage, NSApp.effectiveAppearance.name)) {
                CjguiRememberPreparedStaticRaster(p, node, node.textTextureSourceCredential,
                    node.textTextureCacheKey, node.textTextureByteCount);
                CjguiResetPreparationNodeCursor(p); p.nodeCursor++;
                return CJGUI_INTERNAL_RENDERER_OK;
            }
        }
        p.text = text; p.coverage = coverage;
        p.key = CjguiComposableTextTextureKey(node, p.scale, p.scale, text, coverage);
        uint64_t plannedBytes = 0;
        p.tiles = CjguiPlanComposableTextTiles(coverage, CjguiComposableTextNodeLayoutRect(node),
            p.scale, &plannedBytes);
        p.plannedBytes = plannedBytes;
        if (!p.tiles.count || !p.plannedBytes)
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        CjguiTextRasterSourceCredential *retained =
            CjguiRetainedLayoutRasterSource(node, p.scale, text, coverage, p.tiles);
        BOOL wholeTileSetRetained = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, retained) &&
            CjguiComposableTextTilesAlreadyCovered(node, p.key, p.tiles, p.scale);
        if (wholeTileSetRetained || CjguiAdoptCoveredStaticTextSubset(node, retained, p.key, plannedBytes)) {
            if (wholeTileSetRetained) CjguiAdoptRetainedTextRasterSource(node, retained, p.tiles);
            CjguiRememberPreparedStaticRaster(p, node, retained, p.key, plannedBytes);
            CjguiResetPreparationNodeCursor(p); p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (longColdText) {
            BOOL handled = NO;
            CjguiInternalRendererStatus workerStatus = CjguiStartOrAdoptColdTextLayout(
                ctx, p, node, text, desiredRuns, &handled);
            if (handled) return workerStatus;
        }
        // A changed source gets its OWN TextKit stack. Never mutate the
        // accepted COW layout or rely on the session's mutable run table.
        p.sourceLayout = geometryReuse ? CjguiReadonlyPaintLayout(node,geometryReuse,text) : nil;
        if (!p.sourceLayout) p.sourceLayout = CjguiPrepareTextNodeLayout(node, text, p.scale,
            CjguiComposableDecodeStyleRuns(desiredRuns), ctx);
        if (!p.sourceLayout) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        p.phase = 1;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (p.phase == 1) {
        NSRect coverage = p.coverage;
        p.sourceCredential = CjguiReadonlyRasterCredential(node,p.sourceLayout,p.text,p.scale,coverage,p.tiles);
        if (!p.sourceCredential) return CjguiPreparationUnsupported(ctx,p,node,"raster_source_unavailable");
        p.painter = CjguiCreateSealedRasterLayout(p.sourceCredential);
        if (!p.painter) return CjguiPreparationUnsupported(ctx,p,node,"sealed_painter_unavailable");
        p.textures = [NSMutableArray arrayWithCapacity:p.tiles.count];
        p.phase = 2; return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (p.phase == 2) {
        // One real tile per unit. Pixel normalization and upload stay inside
        // that unit and are counted; they cannot disguise an oversized draw.
        if (p.tileCursor < p.tiles.count) {
            NSRect rect = p.tiles[p.tileCursor].rectValue;
            NSUInteger width = 0, height = 0, rowBytes = 0; uint64_t tileBytes = 0;
            if (!CjguiCheckedComposableTextTextureBytes(NSWidth(rect), NSHeight(rect), p.scale, p.scale,
                &width, &height, &rowBytes, &tileBytes))
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            uint64_t retained = CjguiComposableRetainedTextTextureBytes(ctx);
            if (retained > CjguiComposableTextTextureByteCapacity ||
                tileBytes > CjguiComposableTextTextureByteCapacity - retained)
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            uint64_t actualBytes = 0;
#ifdef CJGUI_INTERNAL_TESTING
            if (ctx.forcedComposableTextPreparationFailures > 0) {
                ctx.forcedComposableTextPreparationFailures--;
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
#endif
            id<MTLTexture> texture = CjguiRasterComposableTextTexture(ctx.view, node, p.scale, p.scale,
                p.text, rect, &actualBytes, p.painter
#ifdef CJGUI_INTERNAL_TESTING
                , CjguiInternalTextWorkReasonStaticCandidate
#endif
                , NULL, 0);
            if (!texture || !actualBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            [p.textures addObject:texture]; p.producedBytes += actualBytes; p.tileCursor++;
            ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                CjguiComposableRetainedTextTextureBytes(ctx));
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (p.producedBytes != p.plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        node.textTexture = p.textures.count == 1 ? p.textures.firstObject : nil;
        node.textTileTextures = p.textures.count > 1 ? [p.textures copy] : nil;
        node.textTileRects = p.tiles.count > 1 ? p.tiles : nil;
        node.textTextureCacheKey = p.key; node.textTextureByteCount = p.producedBytes;
        node.textTextureRect = p.tiles.count == 1 ? p.tiles.firstObject.rectValue : CjguiComposableTextTileUnion(p.tiles);
        node.textTileLayoutOrigin = NSMakePoint(node.node.x, node.node.y);
        node.preparedTextLayout = p.sourceLayout;
        // Publish the provenance to this PRIVATE node only after all tiles.
        node.textTextureSourceCredential = p.sourceCredential;
        node.textVisibilityRasterLayout = (CjguiKeepMultilineSourcePaintLayout(ctx, node) ||
            CjguiObserveAllTextSurfaceFrames()) ? p.painter : nil;
        node.readonlyTextPaintFacts = p.painter.readonlyTextPaintFacts;
        ctx.composableTextLayoutPreparationCount = CjguiSaturatingAddU64(ctx.composableTextLayoutPreparationCount, 1);
        CjguiResetPreparationNodeCursor(p); p.nodeCursor++;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static CjguiInternalRendererStatus CjguiPrepareComposableTextResources(CJGuiInternalSession *ctx) {
    if (!ctx || !ctx.view) {
        if (ctx) (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            "text_prepare.missing_view/node=0", ctx.view != nil, 1);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#define CJGUI_RECORD_TEXT_PREP_FAILURE(name, nodeIdValue, statusValue, actualValue, expectedValue) do { \
    char candidateFailureBranch[128]; \
    snprintf(candidateFailureBranch, sizeof(candidateFailureBranch), "%s:line=%d/node=%llu", (name), \
        __LINE__, (unsigned long long)(nodeIdValue)); \
    (void)CjguiCandidateFailure(ctx, (statusValue), candidateFailureBranch, \
        (uint64_t)(actualValue), (uint64_t)(expectedValue)); \
} while (0)
    // Run declarations are sent before new node values. Prove all new tagged
    // ranges against the final staged values before any TextKit/texture work,
    // including sparse/empty/transparent nodes that later take a fast path.
    for (CJGuiInternalComposableSceneNode *candidate in ctx.stagedComposableNodes) {
        CjguiInternalRendererStatus runStatus = CjguiComposableValidateSelectionBackgroundRuns(
            ctx.composableTextStyleRunsRaw[@(candidate.node.nodeId)] ?: @"", candidate.value ?: @"");
        if (runStatus != CJGUI_INTERNAL_RENDERER_OK) {
            char candidateFailureBranch[128];
            snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                "text_prepare.selection_run_validation/node=%llu", (unsigned long long)candidate.node.nodeId);
            (void)CjguiCandidateFailure(ctx, runStatus, candidateFailureBranch,
                (uint64_t)runStatus, (uint64_t)CJGUI_INTERNAL_RENDERER_OK);
            return runStatus;
        }
    }
    CJGuiInternalMetalView *metalView = ctx.view;
    CGFloat scale = [metalView currentBackingScale];
    scale = MAX(1.0, scale);
    uint64_t sceneBytes = 0, candidateFreshBytes = 0;
    uint64_t retainedAcceptedBytes = CjguiComposableRetainedTextTextureBytes(ctx);
    if (retainedAcceptedBytes > CjguiComposableTextTextureByteCapacity) {
        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_retained_accepted_total", 0,
            CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
            retainedAcceptedBytes, CjguiComposableTextTextureByteCapacity);
        return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
    }
    static NSUInteger tracePreparedRasterRows = 0;
    const BOOL tracePreparedRaster = tracePreparedRasterRows < 512 &&
        getenv("CJGUI_PRIVATE_RASTER_COMMIT_TRACE") != NULL;
    uint64_t preparedRasterStart = tracePreparedRaster ? cjgui_internal_renderer_owner_clock_ns() : 0;
    NSUInteger preparedRasterReused = 0, preparedRasterFullCheck = 0, preparedRasterMismatch = 0;
    NSUInteger reusedTilePlans = 0;
    const BOOL shadowPreparedRaster = tracePreparedRaster &&
        getenv("CJGUI_PRIVATE_RASTER_COMMIT_SHADOW") != NULL;
    NSString *currentAppearance = CjguiUsePreparedStaticRasterValidation()
        ? (NSApp.effectiveAppearance.name ?: @"") : nil;
    NSMutableDictionary<NSNumber *, id> *liveById = nil;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        CJGuiInternalComposableSceneNode *live = CjguiAcceptedTextNode(ctx.composableNodes, node, index, &liveById);
        CjguiPreparedStaticRasterValidation *readyRaster = node.preparedStaticRasterValidation;
        if (readyRaster && node != live) node.preparedStaticRasterValidation = nil;
        if (CjguiComposableTextResourceAcknowledgesActiveLocalInput(node, live)) {
            // The empty value acknowledges the native draft, not the old
            // texture coverage. Admit any newly visible multiline cells from
            // that same draft before accepting the candidate geometry.
            BOOL focusedMultiline = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
            BOOL focusedSingleLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
                node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT;
            if ((focusedMultiline || focusedSingleLine) && CjguiStagedNodeIsFocusedInput(ctx, node) &&
                (focusedMultiline ? CjguiStagedFocusedMultilineTilesNeedPreparation(ctx, node, scale)
                                  : CjguiStagedFocusedSingleLineTilesNeedPreparation(ctx, node, scale))) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_ack",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t freshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = focusedMultiline
                    ? CjguiPrepareStagedFocusedMultilineTiles(ctx, node, scale, retainedAcceptedBytes,
                        candidateFreshBytes, &freshBytes)
                    : CjguiPrepareStagedFocusedSingleLineTiles(ctx, node, scale, retainedAcceptedBytes,
                        candidateFreshBytes, &freshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_ack_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_ack_scene_sum", node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += node.textTextureByteCount;
                candidateFreshBytes += freshBytes;
                ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                    retainedAcceptedBytes + candidateFreshBytes);
                continue;
            }
            // The staged COW node already retains the last active resource.
            // Count it like every other scene-owned texture so this reuse
            // cannot evade the accepted-scene resource cap.
            uint64_t retainedBytes = node.textTextureByteCount;
            if (retainedBytes > 0) {
                if (retainedBytes > CjguiComposableTextTextureByteCapacity ||
                    sceneBytes > CjguiComposableTextTextureByteCapacity - retainedBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE(
                        retainedBytes > CjguiComposableTextTextureByteCapacity
                            ? "text_prepare.budget_ack_retained_bytes" : "text_prepare.budget_ack_retained_scene_sum",
                        node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        retainedBytes > CjguiComposableTextTextureByteCapacity ? retainedBytes : sceneBytes,
                        retainedBytes > CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity
                            : CjguiComposableTextTextureByteCapacity - retainedBytes);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += retainedBytes;
            }
            continue;
        }
        // Decorations are meaningful only while the native TextKit proxy is
        // focused. A sparse staged candidate can still share an accepted
        // active-input node. Copy it before clearing presentation geometry so
        // a failed candidate cannot mutate the accepted selection/caret.
        BOOL hasDecorations = node.textSelectionRects.count > 0 ||
            node.textDeclaredSelectionDecorations.count > 0 ||
            node.textMarkedRects.count > 0 || !NSIsEmptyRect(node.textCaretRect);
        if (node == live && hasDecorations) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                  ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_decorated_live_node",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        CjguiClearComposableTextDecorations(node);
        // Candidate caret is applied after all private layouts are ready. No
        // live overlay declaration is consulted during candidate preparation.
        // Focused single-line and integer bodies use the same preaccept tile
        // admission as multiline. Their native draft can differ from the
        // staged owner value, including the empty preserve acknowledgement.
        if ((node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
             node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) &&
            CjguiStagedNodeIsFocusedInput(ctx, node)) {
            if (CjguiStagedFocusedSingleLineTilesNeedPreparation(ctx, node, scale)) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_single_line",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t freshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = CjguiPrepareStagedFocusedSingleLineTiles(
                    ctx, node, scale, retainedAcceptedBytes, candidateFreshBytes, &freshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_single_line_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                candidateFreshBytes += freshBytes;
            }
            if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_focused_single_scene_sum", node.node.nodeId,
                    CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                    sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                        ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            }
            sceneBytes += node.textTextureByteCount;
            ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                retainedAcceptedBytes + candidateFreshBytes);
            continue;
        }
        BOOL hasGpuText = CjguiComposableNodeHasGpuText(node.node.nodeKind);
        if (hasGpuText) {
            // Run metrics can change the measured clip intersection. Stamp
            // the candidate declaration before deciding whether it has
            // pixels, or the allocation and raster paths can disagree.
            NSString *desiredRuns = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
            if (![(node.styleRunsSignature ?: @"") isEqualToString:desiredRuns]) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_style_signature",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                node.styleRunsSignature = desiredRuns;
            }
        }
        NSString *text = hasGpuText ? CjguiComposableGpuTextValue(node) : @"";
        NSRect textureRect = text.length > 0 && node.node.textAlpha > 0.0
            ? CjguiComposableTextTextureRectForNodeWithText(node, text) : NSZeroRect;
        // A fully clipped node contributes no text pixels. The candidate
        // retains the declared text for the next time the node is visible.
        BOOL shouldClear = NSIsEmptyRect(textureRect);
        if (shouldClear) {
            if (node.textTexture || node.textTileTextures.count > 0 ||
                node.textTextureCacheKey.length > 0 || node.textTextureSourceCredential || node.textTextureByteCount > 0) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_clear_stale_resources",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                node.textTexture = nil; node.textTileTextures = nil; node.textTileRects = nil;
                node.textTextureCacheKey = @""; node.textTextureByteCount = 0;
                node.textTextureSourceCredential = nil; node.textVisibilityRasterLayout = nil;
                node.textTextureRect = NSZeroRect;
            }
            // An EMPTY value that is still inside its clip owns a caret, and the B2
            // invariant says every text node keeps a queryable accepted layout. The
            // pixel path cannot supply one (no tiles, so it never prepares), which
            // left the first empty paragraph answering `pending` forever: no caret on
            // click. Retain the same prepared layout the raster path would have used —
            // zero glyphs, so no texture bytes and no raster work.
            if (text.length > 0) continue;
            // Pixel clipping changes coverage, not this node's source body.
            // A real B selection can already own its exact short layout here;
            // retain that geometry instead of replacing it with an empty body.
            if (node.value.length > 0) continue;
            // Only a node that can own a caret/paragraph belongs in this path. A
            // structure, layer, vector or image node has no text at all; entering it
            // anyway clones the node, and when the rect is thinner than the text
            // inset the preparation returns nil, so the guard below never holds and
            // EVERY refresh clones it again (measured: 18 such nodes x 30 refreshes
            // produced 540 of 570 reported clones).
            if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) {
                // A same-slot kind replacement may inherit accepted text
                // layout state through COW. Retire it once on the candidate;
                // ordinary non-text nodes stay shared verbatim.
                if (node.preparedTextLayout || node.styleRunsSignature.length > 0) {
                    if (node == live) {
                        node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                              ctx.stagedComposableSceneVersion);
                        if (!node) {
                            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_clear_nontext_state",
                                live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                        }
                        ctx.stagedComposableNodes[index] = node;
                    }
                    node.preparedTextLayout = nil;
                    node.styleRunsSignature = @"";
                }
                continue;
            }
            // A text node whose rect cannot hold the inset has a named "no
            // preparable geometry" state: assigning nil is not a change, so do not
            // pay a COW clone for it on every refresh either.
            if (!CjguiComposableEmptyTextLayoutRect(node, NULL)) continue;
            if (node.preparedTextLayout && node.preparedTextLayout.storage.length == 0) continue;
            if (node == live) {
                node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                if (!node) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_empty_layout",
                        live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                }
                ctx.stagedComposableNodes[index] = node;
            }
            node.preparedTextLayout = CjguiPrepareTextNodeLayout(node, @"", scale, nil, ctx);
            if (ctx.composableTextLayoutPreparationCount < UINT64_MAX) {
                ctx.composableTextLayoutPreparationCount += 1;
            }
            continue;
        }
        // A static multiline texture is a reading viewport, not always the
        // document head. Staged nodes are new objects at this point, so the
        // retained overlay scroll must be stamped before the key and sealed
        // raster source are computed; the later committed-node loop alone is
        // too late for this candidate.
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT && ctx.composableSceneOverlay)
            node.multilineTextureScroll = CjguiStagedReadingScrollForNode(ctx, node);
        // The declared caret deliberately does NOT participate in the key: caret arrival,
        // move and leave must not invalidate body pixels. It is drawn as a decoration after
        // the texture (see the shape batch), so only the caret's own rect changes.
        // The same private preparation already formatted this key, planned the
        // tiles and charged their bytes. The full declaration, coverage, scale
        // and TextKit proof still has to match at commit, including live edits.
        BOOL reusedAcceptedPlan = !readyRaster && currentAppearance && !shadowPreparedRaster &&
            CjguiReuseAcceptedTextPlan(ctx, node, live, scale, text, textureRect, currentAppearance);
        NSArray<NSValue *> *readyTiles = reusedAcceptedPlan
            ? ((CjguiTextRasterSourceCredential *)node.textTextureSourceCredential).tiles : readyRaster.source.tiles;
        const BOOL reusePlan = reusedAcceptedPlan || (!shadowPreparedRaster && node != live &&
            CjguiPreparedStaticRasterMatches(ctx, node, readyRaster, scale, text,
                textureRect, readyTiles, currentAppearance) &&
            CjguiComposableTextTilesAlreadyCovered(node, readyRaster.textureKey, readyTiles, scale));
        NSString *key = reusedAcceptedPlan ? node.textTextureCacheKey : reusePlan ? readyRaster.textureKey :
            CjguiComposableTextTextureKey(node, scale, scale, text, textureRect);
        uint64_t nodeBytes = reusedAcceptedPlan ? node.textTextureByteCount : reusePlan ? readyRaster.plannedBytes : 0;
        NSArray<NSValue *> *plannedTiles = reusePlan ? readyTiles :
            CjguiPlanComposableTextTiles(textureRect, CjguiComposableTextNodeLayoutRect(node), scale, &nodeBytes);
        if (plannedTiles.count == 0 || nodeBytes == 0) {
            CJGUI_RECORD_TEXT_PREP_FAILURE(plannedTiles.count == 0
                    ? "text_prepare.budget_plan_has_no_tiles" : "text_prepare.budget_plan_has_zero_bytes",
                node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                plannedTiles.count == 0 ? plannedTiles.count : nodeBytes, 1);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        BOOL covered = reusePlan || CjguiComposableTextTilesAlreadyCovered(node, key, plannedTiles, scale);
        // An untouched accepted object already carries its current proof. A
        // private declaration, including a reordered clone, must qualify and
        // publish a proof for THIS geometry even when every tile is covered.
        CjguiTextRasterSourceCredential *currentSource = nil;
        BOOL alreadyValidated = reusePlan || (covered && node != live &&
            CjguiPreparedStaticRasterMatches(ctx,node,readyRaster,scale,text,textureRect,plannedTiles,currentAppearance));
        if (alreadyValidated && shadowPreparedRaster) {
            CjguiTextRasterSourceCredential *shadow = CjguiRetainedLayoutRasterSource(node,
                scale,text,textureRect,plannedTiles);
            if (!CjguiTextRasterSourceCredentialsEqual(node.textTextureSourceCredential,shadow)) {
                alreadyValidated = NO;
                preparedRasterMismatch++;
            }
        }
        BOOL pixelsMatch = covered && (node == live || alreadyValidated);
        if (alreadyValidated) {
            currentSource = reusedAcceptedPlan ? node.textTextureSourceCredential : readyRaster.source;
            preparedRasterReused++;
            if (tracePreparedRaster && reusePlan) reusedTilePlans++;
        } else if (node != live || !covered) {
            preparedRasterFullCheck++;
            currentSource = CjguiRetainedLayoutRasterSource(node, scale, text, textureRect, plannedTiles);
            pixelsMatch = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, currentSource);
        }
        BOOL needsPreparation = !covered || !pixelsMatch;
        if (needsPreparation && getenv("CJGUI_TEXT_PREPARE_TRACE")) {
            fprintf(stderr, "CJGUI_TEXT_PREPARE node=%llu kind=%u size=%lldx%lld tiles=%lu "
                "text_chars=%lu key_same=%d retained_tiles=%lu width_match=%d\n",
                (unsigned long long)node.node.nodeId, node.node.nodeKind,
                (long long)node.node.width, (long long)node.node.height,
                (unsigned long)plannedTiles.count, (unsigned long)text.length,
                [node.textTextureCacheKey isEqualToString:key],
                (unsigned long)(node.textTileTextures.count ?: (node.textTexture ? 1 : 0)),
                node.preparedTextLayout && fabs(node.preparedTextLayout.container.size.width -
                    ((CGFloat)node.node.width - 14.0)) < 0.001);
        }
        if (getenv("PHAROS_TRACE_RUNS") && node.node.nodeId == 200) {
            fprintf(stderr, "PHAROS_TEXTURE node=200 prep=%d sig=%s cached=%s keyLen=%lu\n",
                    (int)needsPreparation,
                    node.styleRunsSignature ? node.styleRunsSignature.UTF8String : "(nil)",
                    node.textTextureCacheKey ? node.textTextureCacheKey.UTF8String : "(nil)",
                    (unsigned long)key.length);
        }
        // The focused input's visible body comes from the active TextKit
        // refresh that the same commit triggers right after this loop; its
        // static candidate form is never drawn this turn. Keep the previous
        // resource (the safe fallback if focus moves first) and charge its
        // retained bytes like the acknowledge path instead of rasterizing the
        // same body twice per geometry or content turn. The active refresh
        // re-admits its own body against the scene budget afterwards.
        if (needsPreparation && CjguiStagedNodeIsFocusedInput(ctx, node)) {
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_multiline",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t focusedFreshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = CjguiPrepareStagedFocusedMultilineTiles(
                    ctx, node, scale, retainedAcceptedBytes, candidateFreshBytes, &focusedFreshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_multiline_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_focused_multiline_scene_sum", node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += node.textTextureByteCount;
                candidateFreshBytes += focusedFreshBytes;
                ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                    retainedAcceptedBytes + candidateFreshBytes);
                continue;
            }
            uint64_t retainedBytes = node.textTextureByteCount;
                if (retainedBytes > CjguiComposableTextTextureByteCapacity ||
                    sceneBytes > CjguiComposableTextTextureByteCapacity - retainedBytes) {
                CJGUI_RECORD_TEXT_PREP_FAILURE(
                    retainedBytes > CjguiComposableTextTextureByteCapacity
                        ? "text_prepare.budget_focused_retained_bytes"
                        : "text_prepare.budget_focused_retained_scene_sum", node.node.nodeId,
                    CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                    retainedBytes > CjguiComposableTextTextureByteCapacity ? retainedBytes : sceneBytes,
                    retainedBytes > CjguiComposableTextTextureByteCapacity
                        ? CjguiComposableTextTextureByteCapacity
                        : CjguiComposableTextTextureByteCapacity - retainedBytes);
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            }
            sceneBytes += retainedBytes;
            continue;
        }
        if (nodeBytes == 0 || sceneBytes > CjguiComposableTextTextureByteCapacity - nodeBytes) {
            fprintf(stderr, "PHAROS_BUDGET_REJECT node=%llu nodeBytes=%lu sceneBytes=%lu capacity=%lu "
                    "rectW=%.1f rectH=%.1f textUtf16=%lu kind=%u\n",
                    (unsigned long long)node.node.nodeId, (unsigned long)nodeBytes,
                    (unsigned long)sceneBytes, (unsigned long)CjguiComposableTextTextureByteCapacity,
                    (double)NSWidth(textureRect), (double)NSHeight(textureRect),
                    (unsigned long)(text ? text.length : 0), (unsigned)node.node.nodeKind);
            CJGUI_RECORD_TEXT_PREP_FAILURE(nodeBytes == 0
                    ? "text_prepare.budget_scene_node_plan_zero" : "text_prepare.budget_scene_plus_node_plan",
                node.node.nodeId, CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                nodeBytes == 0 ? nodeBytes : sceneBytes,
                nodeBytes == 0 ? 1 : nodeBytes <= CjguiComposableTextTextureByteCapacity
                    ? CjguiComposableTextTextureByteCapacity - nodeBytes : 0);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        sceneBytes += nodeBytes;
        if (!needsPreparation) {
            NSRect tileUnion = plannedTiles.count == 1 ? plannedTiles.firstObject.rectValue :
                CjguiComposableTextTileUnion(plannedTiles);
            BOOL moved = !NSEqualRects(node.textTextureRect, tileUnion) ||
                !NSEqualPoints(node.textTileLayoutOrigin, NSMakePoint(node.node.x, node.node.y));
            if (node == live && moved) {
                node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                ctx.stagedComposableNodes[index] = node;
                currentSource = CjguiRetainedLayoutRasterSource(node, scale, text, textureRect, plannedTiles);
                pixelsMatch = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, currentSource);
                needsPreparation = !pixelsMatch;
            }
            if (!needsPreparation) {
                if (node != live) CjguiAdoptRetainedTextRasterSource(node, currentSource, plannedTiles);
                continue;
            }
        }
        if (node == live) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_candidate_resources",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        uint64_t freshBytes = pixelsMatch
            ? CjguiComposableFreshTextTileBytes(node, key, plannedTiles, scale) : nodeBytes;
        if (freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - candidateFreshBytes) {
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_fresh_candidate_bytes", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                freshBytes, CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - candidateFreshBytes);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        candidateFreshBytes += freshBytes;
#ifdef CJGUI_INTERNAL_TESTING
        if (ctx.forcedComposableTextPreparationFailures > 0) {
            ctx.forcedComposableTextPreparationFailures -= 1;
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.forced_test_failure", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 1, 0);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
#endif
        if (!CjguiComposableTextTexture(metalView, node, scale, scale, text
#ifdef CJGUI_INTERNAL_TESTING
                                        , CjguiInternalTextWorkReasonStaticCandidate
#endif
                                        )) {
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.texture_returned_nil", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
            retainedAcceptedBytes + candidateFreshBytes);
        if (ctx.composableTextLayoutPreparationCount < UINT64_MAX) {
            ctx.composableTextLayoutPreparationCount += 1;
        }
    }
    if (tracePreparedRaster) {
        tracePreparedRasterRows++;
        fprintf(stderr,"CJGUI_PRIVATE_RASTER_COMMIT session=%llu generation=%llu scene=%llu "
            "reused=%lu checked=%lu mismatch=%lu reused_plans=%lu started=%llu ended=%llu\n",
            (unsigned long long)ctx.rendererSessionToken, (unsigned long long)ctx.sessionGeneration,
            (unsigned long long)ctx.stagedComposableSceneVersion, (unsigned long)preparedRasterReused,
            (unsigned long)preparedRasterFullCheck, (unsigned long)preparedRasterMismatch,
            (unsigned long)reusedTilePlans,
            (unsigned long long)preparedRasterStart,
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
    }
    // A selection-only candidate reuses body tiles and the accepted TextKit
    // layout. Derive paint rectangles only after every node has passed resource
    // admission, then publish all of them with this one scene transaction.
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) continue;
        NSData *decoded = CjguiComposableDecodeStyleRuns(
            ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"");
        NSArray<NSDictionary *> *decorations = CjguiComposableDeclaredSelectionDecorations(node, decoded);
        if (!decorations) {
            char candidateFailureBranch[96];
            snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                "declared_selection_decorations/node=%llu", (unsigned long long)node.node.nodeId);
            (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,
                candidateFailureBranch,
                decoded.length / sizeof(CjguiInternalTextStyleRun),
                node.preparedTextLayout.layoutManager.numberOfGlyphs);
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
        if ([(node.textDeclaredSelectionDecorations ?: @[]) isEqualToArray:decorations]) continue;
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        if (node == live) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                  ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_selection_decorations",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        node.textDeclaredSelectionDecorations = decorations;
    }
#undef CJGUI_RECORD_TEXT_PREP_FAILURE
    CjguiCandidateCaretProjection *caret = ctx.stagedCaretProjection;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; ++index) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        BOOL target = caret.present && caret.nodeId == (int64_t)node.node.nodeId &&
            CjguiComposableNodeHasGpuText(node.node.nodeKind);
        if (!target && !node.textCaretIsDeclared) continue;
        if ([ctx.composableNodes containsObject:node]) {
            node = CjguiCloneComposableSceneNode(ctx, node, (uint32_t)index, ctx.stagedComposableSceneVersion);
            if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[index] = node;
        }
        if (node.textCaretIsDeclared) { node.textCaretRect = NSZeroRect; node.textCaretIsDeclared = NO; }
        if (!target) continue;
        NSRect local = caret.rect;
        if (caret.usesByteOffset) {
            CjguiInternalRendererStatus status = CjguiCandidateCaretRect(node, caret.localByte, caret.affinity, &local);
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                char candidateFailureBranch[96];
                snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                    "text_prepare.candidate_caret/node=%llu", (unsigned long long)node.node.nodeId);
                (void)CjguiCandidateFailure(ctx, status, candidateFailureBranch,
                    caret.localByte, [node.preparedTextLayout.storage.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
                return status;
            }
        }
        NSRect nodeRect = CjguiComposableVisualNodeRect(node);
        caret.rect = local;
        // Preserve position geometry even when the focus line is outside the
        // viewport. The normal GPU decoration path applies the node's clip;
        // clipping must not turn a proved layout position into unknown input.
        node.textCaretRect = NSOffsetRect(local, NSMinX(nodeRect), NSMinY(nodeRect));
        node.textCaretIsDeclared = !NSIsEmptyRect(node.textCaretRect);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Active TextKit updates bypass a Cangjie scene transaction, but they still
// replace a scene-owned derived texture. Apply the same accepted-scene budget
// before swapping it so a focused field cannot evade the admission limit.
static BOOL CjguiComposableTextTextureFitsSceneBudget(CJGuiInternalSession *ctx,
                                                       NSArray<CJGuiInternalComposableSceneNode *> *nodes,
                                                       CJGuiInternalComposableSceneNode *replacing,
                                                       uint64_t candidateBytes,
                                                       uint64_t reusableBytes) {
    if (candidateBytes == 0 || candidateBytes > CjguiComposableTextTextureByteCapacity) return NO;
    if (reusableBytes > candidateBytes) return NO;
    uint64_t retained = CjguiComposableRetainedTextTextureBytes(ctx), finalTotal = candidateBytes;
    if (retained > CjguiComposableTextTextureByteCapacity) return NO;
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) continue;
        uint64_t bytes = node.textTextureByteCount;
        if (node == replacing) continue;
        if (bytes > CjguiComposableTextTextureByteCapacity - finalTotal) return NO;
        finalTotal += bytes;
    }
    return finalTotal <= CjguiComposableTextTextureByteCapacity &&
        candidateBytes - reusableBytes <= CjguiComposableTextTextureByteCapacity - retained;
}
