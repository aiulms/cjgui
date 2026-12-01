// Bounded off-main layout worker, immutable results, and release accounting.

#ifdef CJGUI_INTERNAL_TESTING
static atomic_uint_fast64_t CjguiTestSealedRasterLayoutCreateCount = ATOMIC_VAR_INIT(0);
#endif


static CjguiPreparedTextNodeLayout *CjguiCreateSealedRasterLayout(
    CjguiTextRasterSourceCredential *source) {
#ifdef CJGUI_INTERNAL_TESTING
    atomic_fetch_add_explicit(&CjguiTestSealedRasterLayoutCreateCount, 1, memory_order_relaxed);
#endif
    if (!CjguiTextRasterSourceCanSeal(source)) return nil;
    if (source.readonlyGeometry) return source.readonlyGeometry;
    return CjguiTextLayoutCreateSealed(source.frozenAttributedBody, source.layoutDescription,
        source.temporaryAttributeRuns);
}

static CJGuiInternalComposableSceneNode *CjguiTextPreparationNodeSnapshot(
    CjguiTextPreparationWorkerInput *input, NSSize extent) {
    if (!input) return nil;
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    node.node = input.node;
    node.geometry = input.geometry;
    node.styleRunsSignature = input.styleRunsSignature;
    node.value = input.body;
    node.textMeasuredSource = input.body;
    node.textMeasuredWidth = NSWidth(input.textRect);
    node.textMeasuredFontSize = input.node.fontSize;
    node.textMeasuredLetterSpacing = input.node.letterSpacing;
    node.textMeasuredLineHeight = input.node.lineHeightPoints;
    node.textMeasuredFontWeight = input.node.fontWeight;
    node.textMeasuredFontFamily = input.node.fontFamily;
    node.textMeasuredNodeKind = input.node.nodeKind;
    node.textMeasuredExtent = extent;
    node.textMeasureValid = YES;
    return node;
}


static CjguiPreparedTextNodeLayout *CjguiTextPreparationLayoutFromAttributedBody(
    CjguiTextPreparationWorkerInput *input, NSAttributedString *attributedBody) {
    if (!input || !attributedBody || ![attributedBody.string isEqualToString:input.body]) return nil;
    CjguiTextWorkerLayoutOptions settings = {
        .textRect = input.textRect,
        .containerSize = input.containerSize,
        .lineHeightPoints = input.node.lineHeightPoints,
        .containerPadding = input.containerPadding,
        .containerLineBreakMode = input.containerLineBreakMode,
        .containerMaximumNumberOfLines = input.containerMaximumNumberOfLines,
        .containerHeightTracksTextView = input.containerHeightTracksTextView,
        .sourceGraphConfigurationPresent = input.sourceGraphConfigurationPresent,
        .layoutAllowsNonContiguous = input.layoutAllowsNonContiguous,
        .layoutUsesFontLeading = input.layoutUsesFontLeading,
        .layoutShowsInvisibleCharacters = input.layoutShowsInvisibleCharacters,
        .layoutShowsControlCharacters = input.layoutShowsControlCharacters,
    };
    return CjguiTextLayoutCreateForWorker(settings, attributedBody, input.baseFont,
        input.metricSignature, input.sourceTemporaryAttributeRuns);
}


static void CjguiComputeTextWork(CjguiTextPreparationWorkerJob *job,
    CjguiTextPreparationWorkerInput *input, CjguiTextWorkResult *out) {
    CjguiPreparedTextNodeLayout *sourceLayout = nil;
    CjguiPreparedTextNodeLayout *painter = nil;
    CjguiTextRasterSourceCredential *credential = nil;
    NSRect coverage = NSZeroRect;
    NSSize extent = NSZeroSize;
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = nil;
    NSString *failure = @"textkit_worker_failed";
    uint64_t extentTrace = 0, sourceTrace = 0, painterTrace = 0;
    @try {
        BOOL multiline = input.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
        // Multiline coverage is already determined by the node and its
        // clip. Its private TextKit layout supplies the real extent below.
        if (!multiline) {
            extentTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 321, 0);
            extent = [input.body boundingRectWithSize:
                NSMakeSize(NSWidth(input.textRect), CGFLOAT_MAX / 4.0)
                options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                attributes:input.extentAttributes].size;
            CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 321, extentTrace);
            extentTrace = 0;
        }
        if (!isfinite(extent.width) || !isfinite(extent.height) || extent.width < 0 || extent.height < 0) {
            failure = @"textkit_extent_invalid";
        } else {
            CJGuiInternalComposableSceneNode *snapshot = CjguiTextPreparationNodeSnapshot(input, extent);
            coverage = CjguiComposableTextTextureRectForNodeWithText(snapshot, input.body);
            tiles = CjguiPlanComposableTextTiles(
                coverage, CjguiComposableTextNodeLayoutRect(snapshot), input.scale, &plannedBytes);
            sourceTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 322, 0);
            sourceLayout = CjguiTextPreparationLayoutFromAttributedBody(input, input.sourceAttributedBody);
            if (!sourceLayout || !tiles.count || !plannedBytes) {
                failure = @"textkit_source_or_tile_prepare_failed";
            } else {
                    credential = CjguiCreateTextRasterSourceCredentialWithAppearance(
                    snapshot, sourceLayout.storage, sourceLayout.layoutManager, sourceLayout.container,
                    nil, input.body, input.scale, coverage, tiles,
                    NSMakePoint(input.node.x, input.node.y), 0.0, 0, 0, input.appearanceName);
                if (!credential) {
                    failure = @"textkit_source_credential_failed";
                } else if (!CjguiTextPreparationForceCompleteLayout(sourceLayout)) {
                    failure = @"textkit_source_layout_incomplete";
                } else {
                    CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 322, sourceTrace);
                    sourceTrace = 0;
                    painterTrace = CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_BEGIN, 323, 0);
                    painter = CjguiCreateSealedRasterLayout(credential);
                    if (!painter || !CjguiTextPreparationForceCompleteLayout(painter))
                        failure = @"textkit_painter_layout_incomplete";
                    else {
                        if (multiline) {
                            extent = [sourceLayout.layoutManager usedRectForTextContainer:sourceLayout.container].size;
                        }
                        failure = isfinite(extent.width) && isfinite(extent.height) &&
                            extent.width >= 0 && extent.height >= 0 ? @"none" : @"textkit_extent_invalid";
                    }
                }
            }
        }
    } @catch (__unused NSException *exception) {
        failure = @"textkit_worker_exception";
    } @finally {
        CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 321, extentTrace);
        CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 322, sourceTrace);
        CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_PHASE_END, 323, painterTrace);
    }
    *out = (CjguiTextWorkResult){
        .source = sourceLayout, .painter = painter, .credential = credential,
        .coverage = coverage, .extent = extent, .plannedBytes = plannedBytes,
        .tiles = tiles, .failure = failure,
    };
}

static BOOL CjguiTextPreparationRawGeometryVisible(CJGuiInternalComposableSceneNode *node) {
    if (!node) return NO;
    NSRect nodeRect = NSMakeRect(node.node.x, node.node.y,
        MAX(0.0, node.node.width), MAX(0.0, node.node.height));
    NSRect clip = node.geometry.clipCount == 0
        ? NSMakeRect(node.node.clipX, node.node.clipY,
            MAX(0.0, node.node.clipWidth), MAX(0.0, node.node.clipHeight))
        : CjguiComposableVisualClipBounds(node);
    NSRect rawVisual = NSOffsetRect(nodeRect, node.geometry.translateX, node.geometry.translateY);
    return !NSIsEmptyRect(NSIntersectionRect(rawVisual, clip));
}

static BOOL CjguiTextPreparationExtentMemoMatches(CJGuiInternalComposableSceneNode *node,
                                                   NSString *text) {
    if (!node || !text || !node.textMeasureValid) return NO;
    NSRect drawRect = NSInsetRect(NSMakeRect(0.0, 0.0, node.node.width, node.node.height), 7.0, 6.0);
    return node.textMeasuredWidth == NSWidth(drawRect) &&
        node.textMeasuredFontSize == node.node.fontSize &&
        node.textMeasuredLetterSpacing == node.node.letterSpacing &&
        node.textMeasuredLineHeight == node.node.lineHeightPoints &&
        node.textMeasuredFontWeight == node.node.fontWeight &&
        node.textMeasuredFontFamily == node.node.fontFamily &&
        node.textMeasuredNodeKind == node.node.nodeKind &&
        [node.textMeasuredSource isEqualToString:text];
}

static CjguiTextPreparationWorkerInput *CjguiCreateTextPreparationWorkerInput(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *body, NSString *encodedRuns,
    uint64_t *outReservedBytes);

static BOOL CjguiTextPreparationInputMatches(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *preparation, CJGuiInternalComposableSceneNode *node,
    CjguiTextPreparationWorkerInput *input) {
    if (!ctx || !preparation || !node || !input || ctx.destroyed ||
        input.sessionToken != preparation.sessionToken ||
        input.sessionGeneration != ctx.sessionGeneration ||
        input.sessionGeneration != preparation.sessionGeneration ||
        input.preparationId != preparation.preparationId ||
        input.baseSceneVersion != preparation.baseSceneVersion ||
        input.projectionVersion != preparation.projectionVersion ||
        input.bindingEpoch != preparation.bindingEpoch ||
        input.nodeId != node.node.nodeId || input.nodeKind != node.node.nodeKind ||
        ![input.body isEqualToString:node.value] ||
        !NSEqualSizes(input.containerSize, (^{
            NSRect bounds = NSMakeRect(0, 0, node.node.width, node.node.height);
            CGFloat insetY = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
            NSSize size = NSInsetRect(bounds, 7.0, insetY).size;
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
                size.height = CGFLOAT_MAX;
            return size;
        })()) ||
        input.scale != preparation.scale) return NO;
    CjguiInternalRendererComposableNode inputNode = input.node;
    CjguiInternalRendererComposableNode currentNode = node.node;
    CjguiInternalRendererComposableGeometry inputGeometry = input.geometry;
    CjguiInternalRendererComposableGeometry currentGeometry = node.geometry;
    if (memcmp(&inputNode, &currentNode, sizeof(inputNode)) != 0 ||
        memcmp(&inputGeometry, &currentGeometry, sizeof(inputGeometry)) != 0) return NO;
    return YES;
}

static void CjguiCancelTextPreparationWorker(CjguiComposablePreparation *preparation) {
    CjguiTextWorkCancel(preparation.textWork);
}

static CjguiTextPreparationAdmission CjguiStartTextPreparationWorker(
    CjguiComposablePreparation *preparation, CjguiTextPreparationWorkerInput *input,
    uint64_t reservedBytes, uint64_t transferId, uint64_t ownerTurn, BOOL traceLaunch) {
    if (!preparation.textWork) {
        preparation.textWork = [[CjguiTextWorkReservation alloc]
            initWithSession:preparation.sessionToken generation:preparation.sessionGeneration
            preparation:preparation.preparationId];
    }
    return CjguiTextWorkStart(preparation.textWork, input, reservedBytes, transferId, ownerTurn, traceLaunch, CjguiComputeTextWork);
}

static CjguiInternalRendererStatus CjguiStartOrAdoptColdTextLayout(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *text, NSString *desiredRuns,
    BOOL *outHandled) {
    if (outHandled) *outHandled = NO;
    if (!ctx || !preparation || !node || !text || !outHandled ||
        node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || text.length < 1024)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (!CjguiTextPreparationRawGeometryVisible(node)) return CJGUI_INTERNAL_RENDERER_OK;
    *outHandled = YES;
    if (text.length > CjguiTextPreparationWorkerMaxUtf16Length ||
        !CjguiTextPreparationRawGeometryVisible(node))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;

    CjguiTextPreparationWorkerJob *job = preparation.textWork.job;
    if (!job) {
        uint64_t reservedBytes = preparation.textWork.pendingBytes;
        CjguiTextPreparationWorkerInput *input = preparation.textWork.pendingInput;
        if (!input) input = CjguiCreateTextPreparationWorkerInput(
            ctx, preparation, node, text, desiredRuns, &reservedBytes);
        if (!input || !reservedBytes)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiTextPreparationAdmission admission = CjguiStartTextPreparationWorker(
            preparation, input, reservedBytes, 0, CjguiOwnerTraceCurrentTurn(), YES);
        if (admission == CjguiTextPreparationAdmissionNotAdmitted)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        return CJGUI_INTERNAL_RENDERER_OK;
    }

    CjguiTextWorkResult result = {0};
    if (!CjguiTextWorkReadResult(job, &result)) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiTextPreparationWorkerInput *input = result.input;
    CjguiPreparedTextNodeLayout *sourceLayout = result.source;
    CjguiPreparedTextNodeLayout *painter = result.painter;
    CjguiTextRasterSourceCredential *credential = result.credential;
    NSRect coverage = result.coverage;
    NSArray<NSValue *> *tiles = result.tiles;
    NSSize extent = result.extent;
    uint64_t plannedBytes = result.plannedBytes;
    NSString *failure = result.failure;

    if (!CjguiTextPreparationInputMatches(ctx, preparation, node, input)) {
        CjguiCancelTextPreparationWorker(preparation);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (result.state != CjguiTextPreparationWorkerStateReady || !sourceLayout || !painter ||
        !credential || !tiles.count || !plannedBytes || !isfinite(extent.height) ||
        (failure && failure.length)) {
        CjguiCancelTextPreparationWorker(preparation);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }

    // This is the sole graph ownership transfer. The worker has published only
    // after its autorelease pool drained and workerLive became false.
    CjguiTextLayoutBindPosition(sourceLayout, ctx);
    CjguiTextLayoutBindPosition(painter, ctx);
    ctx.positionPrepareCount = CjguiSaturatingAddU64(ctx.positionPrepareCount, 1);
    node.textMeasuredSource = text;
    node.textMeasuredWidth = NSWidth(input.textRect);
    node.textMeasuredFontSize = node.node.fontSize;
    node.textMeasuredLetterSpacing = node.node.letterSpacing;
    node.textMeasuredLineHeight = node.node.lineHeightPoints;
    node.textMeasuredFontWeight = node.node.fontWeight;
    node.textMeasuredFontFamily = node.node.fontFamily;
    node.textMeasuredNodeKind = node.node.nodeKind;
    node.textMeasuredExtent = extent;
    node.textMeasureValid = YES;

    preparation.text = text;
    preparation.coverage = coverage;
    preparation.tiles = tiles;
    preparation.plannedBytes = plannedBytes;
    preparation.key = CjguiComposableTextTextureKey(node, preparation.scale,
        preparation.scale, text, coverage);
    preparation.sourceLayout = sourceLayout;
    preparation.painter = painter;
