// A source-verified image frame is useful after a dynamic resource or
// fit/fill change, but forcing a synchronous readback for unrelated text
// edits would make ordinary refreshes unnecessarily expensive.
static BOOL CjguiScrollKeepsImageProbe(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_SCROLL_KEEP_IMAGE_PROBE");
        enabled = !setting || strcmp(setting, "0") != 0;
    });
    return enabled;
}

static CJGuiInternalComposableSceneNode *CjguiImageScrollAncestor(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes, CJGuiInternalComposableSceneNode *image) {
    if (image.index >= nodes.count || nodes[image.index] != image) return nil;
    for (NSUInteger i = image.index; i > 0; --i) {
        CJGuiInternalComposableSceneNode *ancestor = nodes[i - 1];
        CjguiInternalRendererComposableNode value = ancestor.node;
        if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
            value.effectGroupSubtreeCount > image.index - (i - 1)) {
            return value.scrollProjectionPresent ? ancestor : nil;
        }
    }
    return nil;
}

static BOOL CjguiImageClipFollowsScroll(CJGuiInternalComposableSceneNode *previous,
    CJGuiInternalComposableSceneNode *current, int64_t shift) {
    CjguiInternalRendererComposableNode a = previous.node, b = current.node;
    if (a.clipConstraintCount == 0 || a.clipConstraintCount != b.clipConstraintCount) return NO;
    for (uint32_t i = 0; i < a.clipConstraintCount; ++i) {
        CGFloat ax, ay, aw, ah, ar, bx, by, bw, bh, br;
        CjguiComposableVisualClipConstraintAt(previous, i, &ax, &ay, &aw, &ah, &ar);
        CjguiComposableVisualClipConstraintAt(current, i, &bx, &by, &bw, &bh, &br);
        if (ax != bx || aw != bw || ah != bh || ar != br ||
            (ay != by && ay + (CGFloat)shift != by)) return NO;
    }
    return YES;
}

// Match the scene's actual displaced image against its accepted viewport.
// This proof only suppresses a diagnostic blit. Paint, clipping, texture
// ownership and the input scene still use the new candidate's geometry.
static BOOL CjguiImageMovedWithSameScroll(NSArray<CJGuiInternalComposableSceneNode *> *before,
    NSArray<CJGuiInternalComposableSceneNode *> *after, CJGuiInternalComposableSceneNode *previous,
    CJGuiInternalComposableSceneNode *current) {
    if (previous.index != current.index || previous.node.resourceId != current.node.resourceId ||
        previous.node.acceptedBindingEpoch != current.node.acceptedBindingEpoch ||
        ![(previous.semanticBindingKey ?: @"") isEqualToString:(current.semanticBindingKey ?: @"")]) return NO;
    CJGuiInternalComposableSceneNode *oldViewport = CjguiImageScrollAncestor(before, previous);
    CJGuiInternalComposableSceneNode *newViewport = CjguiImageScrollAncestor(after, current);
    if (!oldViewport || !newViewport) return NO;
    CjguiInternalRendererComposableNode a = oldViewport.node, b = newViewport.node;
    if (a.nodeId != b.nodeId || a.resourceId != b.resourceId || a.acceptedBindingEpoch != b.acceptedBindingEpoch ||
        ![(oldViewport.semanticBindingKey ?: @"") isEqualToString:(newViewport.semanticBindingKey ?: @"")] ||
        a.x != b.x || a.y != b.y || a.width != b.width || a.height != b.height ||
        a.clipX != b.clipX || a.clipY != b.clipY || a.clipWidth != b.clipWidth || a.clipHeight != b.clipHeight ||
        a.scrollMinimum != b.scrollMinimum || a.scrollMaximum != b.scrollMaximum ||
        a.scrollViewportExtent != b.scrollViewportExtent || a.scrollContentExtent != b.scrollContentExtent) return NO;
    int64_t scrollShift, imageShift;
    if (__builtin_sub_overflow(a.scrollOffset, b.scrollOffset, &scrollShift) || scrollShift == 0 ||
        __builtin_sub_overflow(current.node.y, previous.node.y, &imageShift) || imageShift != scrollShift) return NO;
    CjguiInternalRendererComposableGeometry oldGeometry = previous.geometry, newGeometry = current.geometry;
    return oldGeometry.translateX == newGeometry.translateX && oldGeometry.translateY == newGeometry.translateY &&
        oldGeometry.scaleX == newGeometry.scaleX && oldGeometry.scaleY == newGeometry.scaleY &&
        CjguiImageClipFollowsScroll(previous, current, scrollShift);
}

static BOOL CjguiComposableImageContentChanged(NSArray<CJGuiInternalComposableSceneNode *> *before,
                                               NSArray<CJGuiInternalComposableSceneNode *> *after) {
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableSceneNode *> *oldByNodeId = [NSMutableDictionary dictionary];
    for (CJGuiInternalComposableSceneNode *node in before) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) oldByNodeId[@(node.node.nodeId)] = node;
    }
    NSUInteger oldImageCount = oldByNodeId.count;
    NSUInteger newImageCount = 0;
    BOOL retainForScroll = CjguiScrollKeepsImageProbe();
    for (CJGuiInternalComposableSceneNode *node in after) {
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) continue;
        newImageCount += 1;
        CJGuiInternalComposableSceneNode *previous = oldByNodeId[@(node.node.nodeId)];
        if (!previous || ![(previous.imageTextureCacheKey ?: @"") isEqualToString:(node.imageTextureCacheKey ?: @"")] ||
            previous.node.imageContentMode != node.node.imageContentMode ||
            previous.node.x != node.node.x || previous.node.width != node.node.width ||
            previous.node.height != node.node.height || previous.node.clipX != node.node.clipX ||
            previous.node.clipWidth != node.node.clipWidth) return YES;
        if (retainForScroll && (previous.imageTexture != node.imageTexture ||
            previous.imageResourceVersion != node.imageResourceVersion ||
            ![(previous.imageResourcePath ?: @"") isEqualToString:(node.imageResourcePath ?: @"")] ||
            ![(previous.imageResourceId ?: @"") isEqualToString:(node.imageResourceId ?: @"")] ||
            ![(previous.imageTextureContentKey ?: @"") isEqualToString:(node.imageTextureContentKey ?: @"")])) return YES;
        if ((previous.node.y != node.node.y || previous.node.clipY != node.node.clipY ||
            previous.node.clipHeight != node.node.clipHeight) &&
            !(retainForScroll && CjguiImageMovedWithSameScroll(before, after, previous, node))) return YES;
    }
    return oldImageCount != newImageCount;
}

// A generic first-frame readback is intentionally much narrower than the
// renderer: it may only compare a pixel when the final Metal value is fully
// determined by an opaque, unclipped rectangle.  In particular, never clamp
// a centre outside a scroll clip, and never infer an alpha/image result from
// a lower layer.  Exact transparent and image pixels use the testing asset
// path below instead of making this diagnostic guess.
typedef struct {
    // This is the logical centre of the exact drawable texel that the blit
    // will read. It is deliberately not the mathematical centre of a node:
    // at an odd width or non-integral scale those can select different pixels.
    CGFloat logicalX;
    CGFloat logicalY;
    NSUInteger sampleX;
    NSUInteger sampleY;
} CjguiComposableReadbackProbePoint;

static BOOL CjguiComposableNodeContainsVisiblePoint(CJGuiInternalComposableSceneNode *node,
                                                     CGFloat pointX, CGFloat pointY, NSSize viewSize) {
    if (!node || viewSize.width <= 0.0 || viewSize.height <= 0.0) return NO;
    NSRect visual = CjguiComposableVisualNodeRect(node);
    return NSPointInRect(NSMakePoint(pointX, pointY), visual) &&
        CjguiComposablePointInClipChain(pointX, pointY, node) &&
        pointX >= 0 && pointY >= 0 &&
        pointX < viewSize.width && pointY < viewSize.height;
}

// The text body and its active decorations are ordinary Metal commands in a
// node's resolved clip chain. They do not identify a predictable colour from
// the public scene scalar, so they must make the generic opaque probe decline
// that texel. This is intentionally a bounds-only rejection: the exact glyph
// alpha belongs to the immutable native texture and is verified through the
// explicit testing readback path rather than guessed here.
static BOOL CjguiComposableTextPresentationMayAffectVisiblePoint(CJGuiInternalSession *ctx,
                                                                 CJGuiInternalComposableSceneNode *node,
                                                                 CGFloat pointX, CGFloat pointY,
                                                                 NSSize viewSize) {
    if (!CjguiComposableNodeContainsVisiblePoint(node, pointX, pointY, viewSize)) return NO;
    if ((node.textTexture || node.textTileTextures.count > 0) &&
        CjguiComposableRectContainsPoint(NSOffsetRect(node.textTextureRect,
            node.geometry.translateX, node.geometry.translateY), pointX, pointY)) return YES;
    for (NSValue *valueRect in CjguiEffectiveTransferTextSelectionRects(ctx, node)) {
        if (CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
        NSValue *valueRect = decoration[@"rect"];
        if ([valueRect isKindOfClass:NSValue.class] &&
            CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    for (NSValue *valueRect in node.textMarkedRects) {
        if (CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    return CjguiComposableRectContainsPoint(CjguiEffectiveTransferTextCaretRect(ctx, node), pointX, pointY);
}

static BOOL CjguiComposableBorderMayAffectVisiblePoint(CJGuiInternalComposableSceneNode *node,
                                                        CGFloat pointX, CGFloat pointY) {
    CjguiInternalRendererComposableNode value = node.node;
    if (value.borderWidth == 0 || value.borderAlpha <= 0.0) return NO;
    int64_t border = MIN((int64_t)value.borderWidth, MIN(value.width / 2, value.height / 2));
    NSRect rect = CjguiComposableVisualNodeRect(node);
    return pointX < NSMinX(rect) + border || pointX >= NSMaxX(rect) - border ||
        pointY < NSMinY(rect) + border || pointY >= NSMaxY(rect) - border;
}

static BOOL CjguiComposableNodeMayAffectVisiblePoint(CJGuiInternalSession *ctx,
                                                      CJGuiInternalComposableSceneNode *node,
                                                      CGFloat pointX, CGFloat pointY, NSSize viewSize) {
    if (!CjguiComposableNodeContainsVisiblePoint(node, pointX, pointY, viewSize)) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    if (value.fillAlpha > 0.0 ||
        (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture)) return YES;
    if (CjguiComposableTextPresentationMayAffectVisiblePoint(ctx, node, pointX, pointY, viewSize)) return YES;
    return CjguiComposableBorderMayAffectVisiblePoint(node, pointX, pointY);
}

static BOOL CjguiComposableSceneHasPotentialMetalDraw(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        CjguiInternalRendererComposableNode value = node.node;
        if (value.width <= 0 || value.height <= 0 ||
            NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node),
                                              CjguiComposableVisualClipBounds(node)))) continue;
        if (value.fillAlpha > 0.0 || (value.borderWidth > 0 && value.borderAlpha > 0.0) ||
            (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture) ||
            ((node.textTexture || node.textTileTextures.count > 0) && !NSIsEmptyRect(node.textTextureRect)) ||
            CjguiEffectiveTransferTextSelectionRects(ctx, node).count > 0 ||
            CjguiEffectiveDeclaredSelectionDecorations(ctx, node).count > 0 ||
            node.textMarkedRects.count > 0 ||
            !NSIsEmptyRect(CjguiEffectiveTransferTextCaretRect(ctx, node))) return YES;
    }
    return NO;
}

static BOOL CjguiComposableReadbackProbePointForNode(CJGuiInternalComposableSceneNode *node,
                                                      NSSize viewSize, CGSize drawableSize,
                                                      CjguiComposableReadbackProbePoint *outPoint) {
    if (!outPoint || viewSize.width <= 0.0 || viewSize.height <= 0.0 ||
        drawableSize.width < 1.0 || drawableSize.height < 1.0) return NO;
    CGFloat scaleX = drawableSize.width / viewSize.width;
    CGFloat scaleY = drawableSize.height / viewSize.height;
    if (!isfinite(scaleX) || !isfinite(scaleY) || scaleX <= 0.0 || scaleY <= 0.0) return NO;
    NSRect visual = CjguiComposableVisualNodeRect(node);
    CGFloat centreX = NSMidX(visual);
    CGFloat centreY = NSMidY(visual);
    NSInteger pixelX = (NSInteger)floor(centreX * scaleX);
    NSInteger pixelY = (NSInteger)floor(centreY * scaleY);
    if (pixelX < 0 || pixelY < 0 || pixelX >= (NSInteger)drawableSize.width || pixelY >= (NSInteger)drawableSize.height) return NO;
    outPoint->sampleX = (NSUInteger)pixelX;
    outPoint->sampleY = (NSUInteger)pixelY;
    outPoint->logicalX = ((CGFloat)pixelX + 0.5) / scaleX;
    outPoint->logicalY = ((CGFloat)pixelY + 0.5) / scaleY;
    return isfinite(outPoint->logicalX) && isfinite(outPoint->logicalY);
}

static CJGuiInternalComposableSceneNode *CjguiComposableSafeOpaqueProbeNode(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalComposableSceneNode *> *nodes, NSSize viewSize, CGSize drawableSize,
    CjguiComposableReadbackProbePoint *outPoint) {
    // Walk from the top of z order. A later transparent/image/border draw can
    // still change a lower opaque centre, so reject that lower candidate
    // rather than reporting a false colour mismatch.
    for (NSInteger candidateIndex = (NSInteger)nodes.count - 1; candidateIndex >= 0; candidateIndex--) {
        CJGuiInternalComposableSceneNode *candidate = nodes[(NSUInteger)candidateIndex];
        CjguiInternalRendererComposableNode value = candidate.node;
        // An image node first paints its declared fill and then samples an
        // arbitrary (possibly transparent) texture. Its centre is therefore
        // never a generic colour oracle even when the fill itself is opaque.
        if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
            value.fillAlpha < 1.0 || value.width <= 0 || value.height <= 0) continue;
        CjguiComposableReadbackProbePoint point = {0};
        if (!CjguiComposableReadbackProbePointForNode(candidate, viewSize, drawableSize, &point) ||
            !CjguiComposableNodeContainsVisiblePoint(candidate, point.logicalX, point.logicalY, viewSize) ||
            CjguiComposableTextPresentationMayAffectVisiblePoint(ctx, candidate, point.logicalX, point.logicalY, viewSize) ||
            CjguiComposableBorderMayAffectVisiblePoint(candidate, point.logicalX, point.logicalY)) continue;
        BOOL covered = NO;
        for (NSUInteger upperIndex = (NSUInteger)candidateIndex + 1; upperIndex < nodes.count; upperIndex++) {
            if (CjguiComposableNodeMayAffectVisiblePoint(ctx, nodes[upperIndex], point.logicalX, point.logicalY, viewSize)) {
                covered = YES;
                break;
            }
        }
        if (!covered) {
            *outPoint = point;
            return candidate;
        }
    }
    return nil;
}

// A staged replacement must never mutate the live input/overlay snapshot.
// COW callers retain an immutable current node until a Cangjie setter changes
// that index, at which point this copies native-owned scalar/string/texture
// references into one staged node. The texture remains a normal strong
// Objective-C reference and no native handle crosses the ABI.
#ifdef CJGUI_INTERNAL_TESTING
// Bounded distinct-label record of clones: "index:nodeId:kind" plus a count.
// A per-refresh rewrite of untouched nodes shows up as one label whose count
// grows with the sample count, which is the discriminating fact a plain total
// (570 clones) cannot show.
static void CjguiRecordComposableSceneCloneLabel(CJGuiInternalSession *session,
                                                 CJGuiInternalComposableSceneNode *source, uint32_t index) {
    if (!session || !source) return;
    if (!session.testCloneLabels) {
        session.testCloneLabels = [NSMutableArray array];
        session.testCloneLabelCounts = [NSMutableArray array];
    }
    NSString *label = [NSString stringWithFormat:@"%u:%llu:%u", index,
        (unsigned long long)source.node.nodeId, source.node.nodeKind];
    NSUInteger position = [session.testCloneLabels indexOfObject:label];
    if (position == NSNotFound) {
        if (session.testCloneLabels.count >= 64) return;
        [session.testCloneLabels addObject:label];
        [session.testCloneLabelCounts addObject:@1];
        return;
    }
    NSNumber *count = session.testCloneLabelCounts[position];
    session.testCloneLabelCounts[position] = @(count.unsignedLongLongValue + 1);
}
#endif

static CJGuiInternalComposableSceneNode *CjguiCloneComposableSceneNode(
    CJGuiInternalSession *session, CJGuiInternalComposableSceneNode *source, uint32_t index, uint64_t projectionVersion) {
    if (!source) return nil;
    CJGuiInternalComposableSceneNode *copy = [[CJGuiInternalComposableSceneNode alloc] init];
    if (!copy) return nil;
    CjguiInternalRendererComposableNode copiedValue = source.node;
    copiedValue.projectionVersion = projectionVersion;
    copy.node = copiedValue;
    copy.geometry = source.geometry;
    copy.index = index;
    copy.label = [source.label copy] ?: @"";
    copy.value = [source.value copy] ?: @"";
    copy.presentedContentIdentity = source.presentedContentIdentity;
    copy.semanticId = [source.semanticId copy] ?: @"";
    copy.semanticBindingKey = [source.semanticBindingKey copy] ?: @"";
    copy.semanticRowKey = [source.semanticRowKey copy] ?: @"";
    copy.semanticParentRowKey = [source.semanticParentRowKey copy] ?: @"";
    copy.semanticLabel = [source.semanticLabel copy] ?: @"";
    copy.semanticHelp = [source.semanticHelp copy] ?: @"";
    copy.imageResourcePath = [source.imageResourcePath copy] ?: @"";
    copy.imageEncodedData = [source.imageEncodedData copy];
    copy.imageResourceId = [source.imageResourceId copy] ?: @"";
    copy.imageResourceVersion = source.imageResourceVersion;
    copy.imageTextureCacheKey = [source.imageTextureCacheKey copy] ?: @"";
    copy.imageTextureContentKey = [source.imageTextureContentKey copy] ?: @"";
    copy.imageTexture = source.imageTexture;
    copy.styleRunsSignature = [source.styleRunsSignature copy];
    copy.textTextureCacheKey = [source.textTextureCacheKey copy] ?: @"";
    copy.textTextureSourceCredential = source.textTextureSourceCredential;
    copy.preservedValueIsFrozen = source.preservedValueIsFrozen;
    copy.textVisibilityRasterLayout = source.textVisibilityRasterLayout;
    copy.readonlyTextPaintFacts = source.readonlyTextPaintFacts;
    copy.textTexture = source.textTexture;
    copy.textTileTextures = source.textTileTextures;
    copy.textTileRects = source.textTileRects;
    copy.textTextureByteCount = source.textTextureByteCount;
    copy.textTextureRect = source.textTextureRect;
    copy.textTileLayoutOrigin = source.textTileLayoutOrigin;
    copy.textMeasuredSource = source.textMeasuredSource;
    copy.textMeasuredWidth = source.textMeasuredWidth;
    copy.textMeasuredFontSize = source.textMeasuredFontSize;
    copy.textMeasuredLetterSpacing = source.textMeasuredLetterSpacing;
    copy.textMeasuredLineHeight = source.textMeasuredLineHeight;
    copy.textMeasuredFontWeight = source.textMeasuredFontWeight;
    copy.textMeasuredFontFamily = source.textMeasuredFontFamily;
    copy.textMeasuredNodeKind = source.textMeasuredNodeKind;
    copy.textMeasuredExtent = source.textMeasuredExtent;
    copy.textMeasureValid = source.textMeasureValid;
#ifdef CJGUI_INTERNAL_TESTING
    copy.testTextExtentMeasurementCount = source.testTextExtentMeasurementCount;
#endif
    // Geometry-only COW can run after text preparation. The accepted layout
    // belongs to this immutable node generation too; dropping it makes a
    // pure translation turn a previously available caret/IME query into
    // GEOMETRY_EMPTY even though the raster texture was reused.
    copy.preparedTextLayout = source.preparedTextLayout;
    copy.hasVectorGeometry = source.hasVectorGeometry;
    copy.vectorGeometry = source.vectorGeometry;
    copy.vectorAsset = source.vectorAsset;
    copy.textSelectionRects = [source.textSelectionRects copy] ?: @[];
    copy.textSelectionTransferId = source.textSelectionTransferId;
    copy.textDeclaredSelectionDecorations = [source.textDeclaredSelectionDecorations copy] ?: @[];
    copy.textMarkedRects = [source.textMarkedRects copy] ?: @[];
    copy.textCaretRect = source.textCaretRect;
    copy.textCaretIsDeclared = source.textCaretIsDeclared;
    copy.textCaretHidden = source.textCaretHidden;
    copy.textScrollbarRect = source.textScrollbarRect;
    copy.effectTarget = source.effectTarget;
    copy.effectPlacementPixelX = source.effectPlacementPixelX;
    copy.effectPlacementPixelY = source.effectPlacementPixelY;
    copy.effectPlacementExactPixelX = source.effectPlacementExactPixelX;
    copy.effectPlacementExactPixelY = source.effectPlacementExactPixelY;
    // Normalized nodes belong to a single paint preparation, never the input
    // or owner scene. Rebuild them from this candidate's accepted resources.
    copy.effectLocalNodes = nil;
    copy.backdropTarget = source.backdropTarget;
    if (session) {
        if (session.composableSceneCloneCount < UINT64_MAX) session.composableSceneCloneCount += 1;
        if (session.composableSceneNodeAllocationCount < UINT64_MAX) session.composableSceneNodeAllocationCount += 1;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session) {
        CjguiRecordComposableSceneCloneLabel(session, source, index);
    }
#endif
    return copy;
}

static uint64_t CjguiComposableNodeIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return 0;
    return session.composableNodes[nodeIndex].node.nodeId;
}

static int64_t CjguiComposableNodeResourceIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return -1;
    return session.composableNodes[nodeIndex].node.resourceId;
}

static uint32_t CjguiComposableNodeKindAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return 0;
    return session.composableNodes[nodeIndex].node.nodeKind;
}

static CJGuiInternalComposableDataTransferItem *CjguiComposableDataTransferItemForNode(
    CJGuiInternalSession *session, uint64_t nodeId, int64_t resourceId,
    uint32_t nodeKind, uint32_t role) {
    if (!session || session.destroyed) return nil;
    return [session.transfers itemForNode:nodeId resource:resourceId kind:nodeKind
                                   role:role scene:session.composableSceneVersion];
}

// This private type carries only copied source provenance alongside the
// declared public payload type. It is never decoded as a command, used as an
// authorization token, or retained past the FIFO event; the receiving owner
// still validates the immutable offer and its own CAS boundary.
static NSPasteboardType const kCjguiDataTransferSourceMetadataType = @"org.cangjie.cjgui.transfer-source";

static NSData *CjguiDataTransferSourceMetadata(CJGuiInternalComposableDataTransferItem *item) {
    if (!item || item.sourceKind.length == 0 || item.sourceIdentity.length == 0 || item.item.sourceId < 0) return nil;
    NSDictionary *metadata = @{ @"kind": item.sourceKind, @"identity": item.sourceIdentity,
                                @"id": @(item.item.sourceId), @"format": item.format ?: @"" };
    NSError *error = nil;
    return [NSPropertyListSerialization dataWithPropertyList:metadata format:NSPropertyListBinaryFormat_v1_0
                                                      options:0 error:&error];
}

static void CjguiReadDataTransferSourceMetadata(NSPasteboard *pasteboard, NSString *format,
                                                NSString **outKind, NSString **outIdentity, int64_t *outId) {
    if (outKind) *outKind = @"external_pasteboard";
    if (outIdentity) *outIdentity = @"macos";
    if (outId) *outId = 0;
    NSData *data = [pasteboard dataForType:kCjguiDataTransferSourceMetadataType];
    if (!data || data.length > 1024) return;
    NSError *error = nil;
    id value = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:&error];
    if (![value isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *metadata = (NSDictionary *)value;
    NSString *kind = metadata[@"kind"];
    NSString *identity = metadata[@"identity"];
    NSNumber *identifier = metadata[@"id"];
    NSString *metadataFormat = metadata[@"format"];
    if (![kind isKindOfClass:[NSString class]] || ![identity isKindOfClass:[NSString class]] ||
        ![identifier isKindOfClass:[NSNumber class]] || ![metadataFormat isEqualToString:format] ||
        kind.length == 0 || kind.length > 128 || identity.length == 0 || identity.length > 256 ||
        identifier.longLongValue < 0) return;
    if (outKind) *outKind = [kind copy];
    if (outIdentity) *outIdentity = [identity copy];
    if (outId) *outId = identifier.longLongValue;
}

static BOOL CjguiTransferQueueCanRetainForFormat(NSUInteger incoming, NSString *format) {
    BOOL batch = [format isEqualToString:kCjguiLocalImageBatchFormat];
    const NSUInteger budget = batch ? 2 * kCjguiLocalImageBatchMaximumBytes : 2u * 1024u * 1024u;
    if (incoming > budget) return NO;
    NSUInteger remaining = budget - incoming;
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CJGuiInternalSession *live = gCjguiSessions[index];
        if (!live || live.destroyed) continue;
        if (![live.transfers chargeRetainedBytesAgainst:&remaining forImageBatch:batch
                                                  queue:live.pendingInteractions]) return NO;
    }
    return YES;
}

static BOOL CjguiTransferQueueCanRetain(NSUInteger incoming) {
    return CjguiTransferQueueCanRetainForFormat(incoming, nil);
}

static BOOL CjguiEnqueueComposableDataTransferInteraction(
    CJGuiInternalSession *session, uint32_t kind,
    CJGuiInternalComposableDataTransferItem *item, NSString *payload, NSData *binaryData,
    NSString *sourceKind, NSString *sourceIdentity, int64_t sourceId) {
    if (!session || !item || !payload) return NO;
    if (binaryData && !CjguiTransferQueueCanRetain(binaryData.length)) return NO;
    CJGuiInternalTransferDeliveryIdentity *deliveryIdentity = [session.transfers prepareDirectDelivery];
    if (!deliveryIdentity) return NO;
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if (node.node.nodeId != item.item.nodeId || node.node.resourceId != item.item.resourceId ||
            node.node.nodeKind != item.item.nodeKind) continue;
        if (!CjguiEnqueueComposableInteraction(session, kind, node.index, payload, NSMakeRange(0, 0))) return NO;
        CJGuiInternalQueuedInteraction *queued = session.pendingInteractions.lastObject;
        if (!queued || queued.kind != kind || queued.nodeId != item.item.nodeId ||
            queued.projectionVersion != session.composableSceneVersion) return NO;
        [session.transfers stampDirectDelivery:deliveryIdentity on:queued item:item bytes:binaryData
            sourceKind:sourceKind sourceIdentity:sourceIdentity sourceId:sourceId];
#ifdef CJGUI_INTERNAL_TESTING
        CjguiUpdateTestDataTransferRetentionPeaks(session);
#endif
        return YES;
    }
    return NO;
}

static CjguiInternalRendererStatus CjguiCopyComposableDataTransferItem(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item) {
    if (!session || !item || item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    BOOL png = [item.format isEqualToString:@"image/png"];
    NSData *payload = png ? item.binaryPayload : [item.payload dataUsingEncoding:NSUTF8StringEncoding];
    if (!payload || payload.length > item.item.maximumPayloadBytes) {
        return png && payload ? CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE :
            CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferSourceWriteCount += 1;
    session.testDataTransferSourceWriteBytes += (uint64_t)payload.length;
    session.testDataTransferSourceWritePeakBytes = MAX(session.testDataTransferSourceWritePeakBytes,
        (uint64_t)payload.length);
#endif
    NSPasteboardItem *pasteboardItem = [[NSPasteboardItem alloc] init];
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    if (!pasteboardItem || !type) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [pasteboardItem setData:payload forType:type];
    NSData *metadata = CjguiDataTransferSourceMetadata(item);
    if (metadata) [pasteboardItem setData:metadata forType:kCjguiDataTransferSourceMetadataType];
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    if (![pasteboard clearContents] || ![pasteboard writeObjects:@[pasteboardItem]]) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CjguiEnqueueComposableDataTransferInteraction(session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_COPY, item, item.payload, nil,
        item.sourceKind, item.sourceIdentity, item.item.sourceId)
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

static void CjguiReceiveFileTransfer(CJGuiInternalFileTransferOperation *operation,
    BOOL batch, NSUInteger maximum, NSData *bytes, NSString *reason, uint64_t readMicros, uint64_t copyMicros) {
    CJGuiInternalSession *live = CjguiLookupSession(operation.sessionToken);
    if (!live || live.destroyed || live.sessionGeneration != operation.sessionGeneration) return;
    [live.transfers finishFileTransfer:operation batch:batch reservedBytes:maximum
        bytes:bytes reason:reason readMicros:readMicros copyMicros:copyMicros];
}

static CjguiInternalRendererStatus CjguiBeginLocalFileTransfer(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind, uint32_t dropTextOffset16) {
    if (!session || session.destroyed) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    return [session.transfers beginFileTransfer:item pasteboard:pasteboard kind:kind dropOffset:dropTextOffset16
        session:session.rendererSessionToken generation:session.sessionGeneration completion:CjguiReceiveFileTransfer];
}

static NSPasteboardType CjguiLocalImagePasteboardType(NSPasteboard *pasteboard) {
    return [pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL,
        NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]];
}

static CjguiInternalRendererStatus CjguiReadComposableDataTransferItemAtPoint(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind, uint32_t dropTextOffset16) {
    if (!session || !item || !pasteboard || item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if ([item.format isEqualToString:kCjguiLocalImageBatchFormat] && CjguiLocalImagePasteboardType(pasteboard)) {
        return CjguiBeginLocalFileTransfer(session, item, pasteboard, kind, dropTextOffset16);
    }
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    BOOL png = [item.format isEqualToString:@"image/png"];
    if (png && item.item.localPngFileAllowed &&
        [pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL]]) {
        return CjguiBeginLocalFileTransfer(session, item, pasteboard, kind, 0);
    }
    if (png && !CjguiTransferQueueCanRetain(item.item.maximumPayloadBytes)) {
        if (CjguiDataTransferTraceEnabled()) NSLog(@"cjgui: transfer read rejected reason=png_queue_budget_exceeded");
        return CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED;
    }
    uint64_t fetchStarted = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    NSData *data = [pasteboard dataForType:type];
    uint64_t fetchEnded = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    if (!data || data.length > item.item.maximumPayloadBytes) {
        if (png && CjguiDataTransferTraceEnabled()) {
            NSLog(@"cjgui: transfer read rejected reason=%@ materialized_bytes=%lu fetch_us=%llu",
                  data ? @"png_payload_too_large" : @"png_unavailable", (unsigned long)data.length,
                  (unsigned long long)(fetchEnded >= fetchStarted ? fetchEnded - fetchStarted : 0));
        }
        return png && data ? CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE :
            CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferReadCount += 1;
    session.testDataTransferReadBytes += (uint64_t)data.length;
    session.testDataTransferReadPeakBytes = MAX(session.testDataTransferReadPeakBytes, (uint64_t)data.length);
#endif
    NSString *payload = png ? @"" : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!payload) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferParseCount += 1;
    session.testDataTransferParseBytes += (uint64_t)data.length;
    session.testDataTransferParsePeakBytes = MAX(session.testDataTransferParsePeakBytes, (uint64_t)data.length);
#endif
    NSString *sourceKind = nil;
    NSString *sourceIdentity = nil;
    int64_t sourceId = 0;
    CjguiReadDataTransferSourceMetadata(pasteboard, item.format, &sourceKind, &sourceIdentity, &sourceId);
    BOOL queued = CjguiEnqueueComposableDataTransferInteraction(session, kind, item, payload,
                                                                 png ? data : nil,
                                                                 sourceKind, sourceIdentity, sourceId);
    if (png && CjguiDataTransferTraceEnabled()) {
        uint64_t copiedAt = (uint64_t)(CACurrentMediaTime() * 1000000.0);
        NSLog(@"cjgui: transfer read bytes=%lu fetch_us=%llu queue_copy_us=%llu queued=%@",
              (unsigned long)data.length,
              (unsigned long long)(fetchEnded >= fetchStarted ? fetchEnded - fetchStarted : 0),
              (unsigned long long)(copiedAt >= fetchEnded ? copiedAt - fetchEnded : 0),
              queued ? @"true" : @"false");
    }
    return queued ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

static CjguiInternalRendererStatus CjguiReadComposableDataTransferItem(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind) {
    return CjguiReadComposableDataTransferItemAtPoint(session, item, pasteboard, kind, UINT32_MAX);
}
