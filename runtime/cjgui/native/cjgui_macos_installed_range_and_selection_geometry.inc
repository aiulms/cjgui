// Owner declarations are immutable accepted-scene data. A target proxy can
// override only its own exact installation scene. Other fragments keep their
// accepted declarations; the session publication fence prevents this mixed
// intermediate projection from reaching a frame. A newer full scene supplies
// current declarations for all fragments together, without double proxy paint.
static NSArray<NSDictionary *> *CjguiEffectiveDeclaredSelectionDecorations(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node) {
    NSArray<NSDictionary *> *declared = node.textDeclaredSelectionDecorations ?: @[];
    if (declared.count == 0) return declared;
    if (!ctx || !node || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay ||
        !ctx.installedRangeBasis ||
        ctx.composableSceneVersion < ctx.installedRangeBasis.candidate.installedSceneVersion)
        return declared;

    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!basis.active || basis.chainClosed || !basis.hasReceipt || !basis.selectionTransferId ||
        basis.candidate.nonce != basis.selectionTransferId ||
        basis.candidate.rendererSessionGeneration != ctx.sessionGeneration ||
        basis.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        basis.candidate.nodeId != ctx.ownedTextSessionNodeId ||
        basis.candidate.resourceId != ctx.ownedTextSessionResourceId ||
        ctx.installedRangeObservedAckVersion != basis.candidate.ownerVersion ||
        ctx.installedRangeProxyGeneration != basis.proxyGeneration ||
        !overlay.inputProxy || basis.proxy != overlay.inputProxy ||
        overlay.installedRangeSelectionRevision != basis.selectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay))
        return declared;

    NSRange actual = overlay.inputProxy.selectedRange;
    if (actual.location != basis.actualSelectionStart16 || NSMaxRange(actual) != basis.actualSelectionEnd16)
        return declared;
    NSData *actualBody = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
                                                   allowLossyConversion:NO];
    if (!actualBody || ![actualBody isEqualToData:basis.sourceUtf8]) return declared;

    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.view.composableNodes;
    if (node.index >= nodes.count || nodes[node.index] != node)
        return declared;

    BOOL targetNode = node.node.nodeId == basis.candidate.nodeId &&
        node.node.resourceId == basis.candidate.resourceId;
    if (targetNode) {
        if (overlay.activeProjectionVersion != node.node.projectionVersion) return declared;
        NSData *nodeBody = [(node.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                                  allowLossyConversion:NO];
        if (!nodeBody || ![nodeBody isEqualToData:basis.sourceUtf8]) return declared;
        // Proxy-derived range geometry belongs only to the exact scene whose
        // transfer installed it. A newer accepted scene carries fresh owner
        // declarations, including any cross-fragment selection, and wins as a
        // whole rather than being replaced by this local proxy projection.
        if (ctx.composableSceneVersion == basis.candidate.installedSceneVersion) return @[];
        return declared;
    }

    // Coverage handoff for every OTHER visible fragment. The transfer proves nothing about these
    // nodes: its proxy range lies inside the target fragment, and their owner declarations were
    // accepted by the very scene that is still current. Retiring them together was an over-reach --
    // it blanked every non-target fragment for the whole window between installing the transfer and
    // accepting the next scene, so a cross-fragment drag lost its highlight on all but the dragged
    // fragment and got it back only when the next scene landed (the user's "cross-fragment highlight
    // repeatedly disappears"). This keeps the owner's LAST ACCEPTED statement, which is what the
    // accepted scene is authoritative for; nothing is remembered from a superseded scene, because a
    // newer accepted scene takes the branch above and each node answers from its own declaration.
    return declared;
}

// Project a candidate proxy range through the exact already-prepared layout
// that will be accepted with the node. This helper is pure with respect to the
// scene: it never lays out text or mutates declared owner decorations.
static BOOL CjguiSelectionGeometryReject(CJGuiInternalSession *ctx, const char *reason,
    uint64_t actual, uint64_t expected) {
    (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, reason, actual, expected);
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (trace && strcmp(trace, "1") == 0)
        fprintf(stderr, "CJGUI_SELECTION_GEOMETRY reject=%s\n", reason ?: "unknown");
    return NO;
}

static void CjguiLogSelectionGeometryBodyMismatch(CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *prepared, NSTextView *proxy) {
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (!trace || strcmp(trace, "1") != 0 || !node || !proxy) return;
    NSString *nodeBody = node.value ?: @"";
    NSString *layoutBody = prepared.storage.string ?: @"";
    NSString *proxyBody = proxy.string ?: @"";
    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect localTextRect = NSZeroRect;
    (void)CjguiComposableEmptyTextLayoutRect(node, &localTextRect);
    NSRect textRect = NSOffsetRect(localTextRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect layoutRect = prepared ? prepared.textRect : NSZeroRect;
    NSRect clipRect = CjguiComposableVisualClipBounds(node);
    NSRect textureRect = CjguiComposableTextTextureRectForNode(node);
    fprintf(stderr, "CJGUI_SELECTION_GEOMETRY_MISMATCH node=%llu kind=%u "
        "value16=%lu valueHash=%016llx layout16=%lu layoutHash=%016llx "
        "proxy16=%lu proxyHash=%016llx firstUnlaid=%lu "
        "storage=%p proxyStorage=%p sameStorage=%u layoutManager=%p proxyLayoutManager=%p sameLayoutManager=%u "
        "container=%p proxyContainer=%p sameContainer=%u "
        "nodeRect=%.3f,%.3f,%.3f,%.3f textRect=%.3f,%.3f,%.3f,%.3f "
        "layoutRect=%.3f,%.3f,%.3f,%.3f clip=%.3f,%.3f,%.3f,%.3f "
        "texture=%.3f,%.3f,%.3f,%.3f\n",
        (unsigned long long)node.node.nodeId, node.node.nodeKind,
        (unsigned long)nodeBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(nodeBody),
        (unsigned long)layoutBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(layoutBody),
        (unsigned long)proxyBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(proxyBody),
        (unsigned long)(prepared ? prepared.layoutManager.firstUnlaidCharacterIndex : 0),
        prepared.storage, proxy.textStorage, prepared.storage == proxy.textStorage,
        prepared.layoutManager, proxy.layoutManager, prepared.layoutManager == proxy.layoutManager,
        prepared.container, proxy.textContainer, prepared.container == proxy.textContainer,
        NSMinX(nodeRect), NSMinY(nodeRect), NSWidth(nodeRect), NSHeight(nodeRect),
        NSMinX(textRect), NSMinY(textRect), NSWidth(textRect), NSHeight(textRect),
        NSMinX(layoutRect), NSMinY(layoutRect), NSWidth(layoutRect), NSHeight(layoutRect),
        NSMinX(clipRect), NSMinY(clipRect), NSWidth(clipRect), NSHeight(clipRect),
        NSMinX(textureRect), NSMinY(textureRect), NSWidth(textureRect), NSHeight(textureRect));
}

static BOOL CjguiBuildAcceptedTextSelectionGeometry(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *prepared, NSTextView *proxy, NSRange selection,
    NSArray<NSValue *> **outRects, NSRect *outCaret, BOOL keepSourceCaret) {
    if (outRects) *outRects = @[];
    if (outCaret) *outCaret = NSZeroRect;
    if (!node || !proxy ||
        !CjguiComposableNodeHasGpuText(node.node.nodeKind))
        return CjguiSelectionGeometryReject(ctx, "node-layout-proxy-kind", (node ? 1 : 0) | (proxy ? 2 : 0) | ((node && CjguiComposableNodeHasGpuText(node.node.nodeKind)) ? 4 : 0), 7);
    NSString *nodeBody = node.value ?: @"";
    NSString *proxyBody = proxy.string ?: @"";
    if (![proxyBody isEqualToString:nodeBody]) {
        CjguiLogSelectionGeometryBodyMismatch(node, prepared, proxy);
        return CjguiSelectionGeometryReject(ctx, "proxy-body-mismatch", CjguiSelectionGeometryTextHash(proxyBody), CjguiSelectionGeometryTextHash(nodeBody));
    }
    if (!NSEqualRanges(proxy.selectedRange, selection) || proxy.hasMarkedText)
        return CjguiSelectionGeometryReject(ctx, "proxy-range-or-marked-text", (uint64_t)(uint32_t)proxy.selectedRange.location | ((uint64_t)(uint32_t)proxy.selectedRange.length << 32), (uint64_t)(uint32_t)selection.location | ((uint64_t)(uint32_t)selection.length << 32));
    if (selection.location == NSNotFound || selection.location > nodeBody.length ||
        NSMaxRange(selection) > nodeBody.length ||
        !NSEqualRanges(CjguiComposedSelection(nodeBody, selection.location, NSMaxRange(selection)), selection))
        return CjguiSelectionGeometryReject(ctx, "selection-invalid-or-not-composed", NSMaxRange(selection), nodeBody.length);

    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect nominalLocalTextRect = NSZeroRect;
    (void)CjguiComposableEmptyTextLayoutRect(node, &nominalLocalTextRect);
    NSRect textRect = NSOffsetRect(nominalLocalTextRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect visible = NSIntersectionRect(textRect, CjguiComposableVisualClipBounds(node));
    // A global accepted selection can target a fragment that is currently
    // fully outside the viewport. Its semantic body and installed proxy range
    // remain authoritative, while the accepted scene has no pixels to paint.
    // Prove that from the node's nominal text box and current clip before
    // consulting its optional/empty raster layout placeholder.
    // A candidate's real collapsed proxy still owes its source focus position
    // when its fragment is outside the viewport. Its completed private layout
    // proves that position; the GPU applies the clip when painting it.
    if (NSIsEmptyRect(visible) && !(keepSourceCaret && selection.length == 0)) return YES;

    if (!prepared || !prepared.storage || !prepared.layoutManager || !prepared.container)
        return CjguiSelectionGeometryReject(ctx, "layout-components-missing", (prepared ? 1 : 0) | (prepared.storage ? 2 : 0) | (prepared.layoutManager ? 4 : 0) | (prepared.container ? 8 : 0), 15);
    if (![prepared.storage.string isEqualToString:nodeBody]) {
        CjguiLogSelectionGeometryBodyMismatch(node, prepared, proxy);
        return CjguiSelectionGeometryReject(ctx, "layout-body-mismatch", CjguiSelectionGeometryTextHash(prepared.storage.string), CjguiSelectionGeometryTextHash(nodeBody));
    }
    if (!NSEqualRects(prepared.textRect, nominalLocalTextRect))
        return CjguiSelectionGeometryReject(ctx, "layout-text-rect-mismatch", 0, 1);
    if (prepared.layoutManager.firstUnlaidCharacterIndex < prepared.storage.length)
        return CjguiSelectionGeometryReject(ctx, "layout-not-full", prepared.layoutManager.firstUnlaidCharacterIndex, prepared.storage.length);

    BOOL alignToTextLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    NSArray<NSValue *> *rects = @[];
    if (!NSIsEmptyRect(visible) && selection.length > 0) {
        CjguiSelectionPaintGeometry *geometry =
            CjguiPreparedSelectionPaintGeometry(prepared, selection, textRect, visible, alignToTextLine);
        if (!geometry) return CjguiSelectionGeometryReject(ctx, "selection-geometry-unresolved", 0, 1);
        rects = geometry.rects;
        if (rects.count == 0 && geometry.completion != CjguiSelectionPaintGeometryCompleteClippedEmpty)
            return CjguiSelectionGeometryReject(ctx, "selection-has-no-visible-geometry", rects.count, 1);
        if (rects.count > 1024) return CjguiSelectionGeometryReject(ctx, "selection-geometry-limit", rects.count, 1024);
    }

    NSRect caret = NSZeroRect;
    if (selection.length == 0 && (keepSourceCaret || !NSIsEmptyRect(visible))) {
        if (nodeBody.length == 0) {
            CGFloat lineHeight = MAX(1.0, prepared.defaultLineHeight);
            caret = NSMakeRect(NSMinX(textRect) + prepared.container.lineFragmentPadding,
                NSMinY(textRect) + 2.0, 1.5, MAX(1.0, lineHeight - 4.0));
        } else {
            NSLayoutManager *layout = prepared.layoutManager;
            NSTextContainer *container = prepared.container;
            NSUInteger location = selection.location;
            NSUInteger character = location >= nodeBody.length ? nodeBody.length - 1 : location;
            NSUInteger glyph = [layout glyphIndexForCharacterAtIndex:character];
            BOOL extraLine = location == nodeBody.length && layout.extraLineFragmentTextContainer == container &&
                !NSIsEmptyRect(layout.extraLineFragmentRect);
            NSRange lineGlyphs = NSMakeRange(0, 0);
            NSRect line = extraLine ? layout.extraLineFragmentRect :
                [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&lineGlyphs];
            CGFloat x;
            if (extraLine) {
                x = NSMinX(layout.extraLineFragmentUsedRect);
            } else if (location < nodeBody.length) {
                x = [layout locationForGlyphAtIndex:glyph].x;
            } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                x = CjguiMultilineTerminalInsertionX(layout, nodeBody.length, glyph, line);
            } else {
                x = NSMaxX([layout boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container]);
            }
            NSRect paintLine = line;
            if (alignToTextLine && !extraLine) {
                paintLine = CjguiPreparedTextDecorationLine(prepared, lineGlyphs, line);
            } else {
                paintLine.origin.y += 2.0;
                paintLine.size.height = MAX(1.0, NSHeight(line) - 4.0);
            }
            caret = NSMakeRect(NSMinX(textRect) + x, NSMinY(textRect) + NSMinY(paintLine),
                1.5, MAX(1.0, NSHeight(paintLine)));
        }
        if (!keepSourceCaret) caret = NSIntersectionRect(caret, visible);
    }
    if (outRects) *outRects = [rects copy];
    if (outCaret) *outCaret = caret;
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (trace && strcmp(trace, "1") == 0)
        fprintf(stderr, "CJGUI_SELECTION_GEOMETRY prepared node=%llu kind=%u full=%lu range=%lu:%lu rects=%lu caret=%.2f,%.2f,%.2f,%.2f\n",
            (unsigned long long)node.node.nodeId, node.node.nodeKind,
            (unsigned long)prepared.storage.length, (unsigned long)selection.location,
            (unsigned long)selection.length, (unsigned long)rects.count,
            caret.origin.x, caret.origin.y, caret.size.width, caret.size.height);
    return YES;
}

// A transfer-created geometry array is usable only while the exact accepted
// scene, body, proxy, owner acknowledgement, and installed selection receipt
// that produced it remain current. Stale tagged rectangles fail closed; the
// immutable owner declaration path remains independently available.
static BOOL CjguiCandidateSelectionGeometryMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    return c && c.candidateSceneTransfer && c.candidateInstallReady &&
        ctx.selectionPaintPublishingScene==c.bSceneVersion && ctx.composableSceneVersion==c.bSceneVersion &&
        node.textSelectionTransferId==c.transferId && node.node.nodeId==c.bNodeId &&
        node.node.resourceId==c.bResourceId && node.node.nodeKind==c.bNodeKind &&
        node.node.projectionVersion==c.bProjectionVersion && [node.value isEqualToString:c.bBody] &&
        [c.preparedOverlay.inputProxy.string isEqualToString:c.bBody] &&
        NSEqualRanges(c.preparedOverlay.inputProxy.selectedRange,c.bSelection) &&
        !c.preparedOverlay.inputProxy.hasMarkedText;
}

static BOOL CjguiTransferSelectionGeometryReceiptMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CJGuiInternalComposableSceneNode *node) {
    if (!ctx || !overlay || !node) return NO;
    uint64_t geometryTransferId = node.textSelectionTransferId;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!geometryTransferId || geometryTransferId != overlay.installedSourceSelectionGeometryTransferId ||
        !basis || basis.selectionTransferId != geometryTransferId ||
        node.node.nodeId != basis.candidate.nodeId || node.node.resourceId != basis.candidate.resourceId ||
        ctx.destroyed || !ctx.view || !basis.active || basis.chainClosed || !basis.hasReceipt ||
        !basis.selectionTransferId || basis.candidate.nonce != basis.selectionTransferId ||
        basis.candidate.rendererSessionGeneration != ctx.sessionGeneration ||
        basis.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        basis.candidate.nodeId != ctx.ownedTextSessionNodeId ||
        basis.candidate.resourceId != ctx.ownedTextSessionResourceId ||
        ctx.installedRangeObservedAckVersion != basis.candidate.ownerVersion ||
        ctx.installedRangeProxyGeneration != basis.proxyGeneration ||
        !overlay.inputProxy || basis.proxy != overlay.inputProxy ||
        overlay.installedRangeSelectionRevision != basis.selectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
        ctx.composableSceneVersion != basis.candidate.installedSceneVersion ||
        overlay.activeProjectionVersion != node.node.projectionVersion ||
        node.index >= ctx.view.composableNodes.count || ctx.view.composableNodes[node.index] != node ||
        !CjguiComposableNodeHasGpuText(node.node.nodeKind)) return NO;
    NSData *proxyBody = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
                                                   allowLossyConversion:NO];
    NSData *nodeBody = [(node.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                             allowLossyConversion:NO];
    if (!proxyBody || !nodeBody || ![proxyBody isEqualToData:basis.sourceUtf8] ||
        ![nodeBody isEqualToData:basis.sourceUtf8] ||
        overlay.inputProxy.selectedRange.location != basis.actualSelectionStart16 ||
        NSMaxRange(overlay.inputProxy.selectedRange) != basis.actualSelectionEnd16) return NO;
    return YES;
}

static NSArray<NSValue *> *CjguiEffectiveTransferTextSelectionRects(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node) {
    if (!node) return @[];
    if (!node.textSelectionTransferId) return node.textSelectionRects ?: @[];
    if (!CjguiCandidateSelectionGeometryMatches(ctx,node) &&
        !CjguiTransferSelectionGeometryReceiptMatches(ctx, ctx.composableSceneOverlay, node)) return @[];
    return node.textSelectionRects ?: @[];
}

static NSRect CjguiEffectiveTransferTextCaretRect(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    if (!node) return NSZeroRect;
    if (!node.textSelectionTransferId || node.textCaretIsDeclared) return node.textCaretRect;
    if (!CjguiCandidateSelectionGeometryMatches(ctx,node) &&
        !CjguiTransferSelectionGeometryReceiptMatches(ctx, ctx.composableSceneOverlay, node)) return NSZeroRect;
    return node.textCaretRect;
}

static BOOL CjguiSourceInstallCanRetainActualProxy(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, NSString *expected) {
    if (!ctx || !overlay || !expected) return NO;
    uint64_t expectedBytes=[expected lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (expectedBytes>65536u) return NO;
    NSData *actual=[overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!actual) return NO;
    if (actual.length<=65536u) return YES;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if (!basis || !basis.active || basis.chainClosed || ctx.installedRangeProvisional ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
        !CjguiInstalledRangeBasisMatchesActual(ctx,overlay) ||
        ![actual isEqualToData:basis.sourceUtf8] ||
        basis.candidate.sourceEndByte<basis.candidate.sourceStartByte ||
        basis.candidate.sourceEndByte-basis.candidate.sourceStartByte!=actual.length ||
        actual.length>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        ctx.installedRangeBytesUsed<actual.length ||
        ctx.installedRangeBytesUsed>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        ctx.installedRangeBytesReserved>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY-ctx.installedRangeBytesUsed)
        return NO;
    return YES;
}

static BOOL CjguiInstalledRangeScopeMatchesCurrent(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeState *state) {
    return ctx && !ctx.destroyed && overlay && state && ctx.ownedTextSessionEnabled &&
        ctx.sessionGeneration == state.candidate.rendererSessionGeneration &&
        ctx.ownedTextSessionNodeId == state.candidate.nodeId &&
        ctx.ownedTextSessionResourceId == state.candidate.resourceId &&
        ctx.ownedTextSessionBindingEpoch == state.candidate.bindingEpoch &&
        (ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (state.selectionTransferId && ctx.ownedTextSessionNodeKind == state.proxyNodeKind)) &&
        overlay.activeNodeId == state.candidate.nodeId &&
        overlay.activeNodeResourceId == state.candidate.resourceId &&
        (overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (state.selectionTransferId && overlay.activeNodeKind == state.proxyNodeKind));
}

static BOOL CjguiActualSourceCanOwnComposition(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay) {
    return overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        overlay.activeNodeId == ctx.ownedTextSourceNodeId &&
        overlay.activeNodeResourceId == ctx.ownedTextSourceResourceId &&
        ctx.ownedTextSourceNodeKind == overlay.activeNodeKind &&
        !ctx.sourceHandoffInputBlocked && !ctx.installedRangeProvisional &&
        !ctx.installedRangeReservation && !ctx.claimedInstalledRangeIntent && !ctx.pumpedInstalledRangeIntent &&
        ctx.installedRangeLocalTailSequence == ctx.installedRangeObservedAckSequence &&
        CjguiInstalledRangeBasisIdentityMatchesActual(ctx, overlay);
}

static BOOL CjguiSourceCompositionMatchesActual(CJGuiInternalComposableInputProxy *proxy) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *ctx = overlay.session;
    return proxy.compositionSessionOwned && proxy.compositionSourceBasis &&
        proxy.compositionSourceBasis == ctx.installedRangeBasis && proxy == overlay.inputProxy &&
        proxy.compositionSessionNodeId == overlay.activeNodeId &&
        proxy.compositionSessionResourceId == overlay.activeNodeResourceId &&
        proxy.compositionSessionNodeKind == overlay.activeNodeKind &&
        proxy.compositionSessionEpoch == ctx.ownedTextSessionBindingEpoch &&
        CjguiActualSourceCanOwnComposition(ctx, overlay);
}

static void CjguiBeginSourceCompositionMutation(CJGuiInternalComposableInputProxy *proxy, NSRange range) {
    NSUInteger length = proxy.string.length;
    proxy.compositionSourceMutation = CjguiSourceCompositionMatchesActual(proxy) &&
        range.location <= length && range.length <= length - range.location;
    proxy.compositionSourceMutationRange = range;
}

static BOOL CjguiPendingSourceRestoreKeepsCompositionChoice(CJGuiInternalComposableInputProxy *proxy,
    NSRange replacement) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *ctx = overlay.session;
    CjguiSelectionTransferCapsule *choice = ctx.selectionTransferCapsule;
    // A source choice already painted by the same adapter can have an
    // outstanding publication of that exact choice. Its private preparation
    // cannot block the first marked character at the actual source.
    return choice && choice.transferId == ctx.selectionTransferId && choice.window == ctx.window &&
        choice.overlay == overlay && choice.proxy == proxy && ctx.window.isKeyWindow &&
        !choice.ownerHandoff && !choice.caretInputBranch && !choice.commandTextContext &&
        !choice.pointerSelectionDispatch && choice.aInstalledRangeBasis == ctx.installedRangeBasis &&
        choice.aProxyGeneration == ctx.installedRangeProxyGeneration &&
        choice.aSelectionRevision == overlay.installedRangeSelectionRevision &&
        choice.aOwnedTextSessionBindingEpoch == ctx.ownedTextSessionBindingEpoch &&
        choice.bNodeId == choice.aNodeId && choice.bResourceId == choice.aResourceId &&
        choice.bNodeKind == choice.aNodeKind &&
        NSEqualRanges(choice.aSelection, proxy.selectedRange) && NSEqualRanges(choice.bSelection, replacement) &&
        NSEqualRanges(proxy.selectedRange, replacement) && [choice.aBody.string isEqualToString:proxy.string] &&
        [choice.bBody isEqualToString:proxy.string] && CjguiActualSourceCanOwnComposition(ctx, overlay);
}

static void CjguiRetireInstalledRangeReservation(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *reservation) {
    if (!ctx || !reservation || ctx.installedRangeReservation != reservation) return;
    ctx.installedRangeBytesReserved = ctx.installedRangeBytesReserved >= reservation.chargedBytes
        ? ctx.installedRangeBytesReserved - reservation.chargedBytes : 0;
    ctx.installedRangeSlotsReserved = ctx.installedRangeSlotsReserved >= reservation.reservedSlots
        ? ctx.installedRangeSlotsReserved - reservation.reservedSlots : 0;
    ctx.installedRangeReservation = nil;
}

static BOOL CjguiEnqueueInstalledRangeInteraction(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *intent, BOOL ownedInvalid) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInternalInstalledRangeIntent c = intent.value;
    NSString *replacement = intent.replacement
        ? [[NSString alloc] initWithData:intent.replacement encoding:NSUTF8StringEncoding] : @"";
    CJGuiInternalQueuedInteraction *queued = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED
        recordIndex:overlay.activeNodeIndex >= 0 ? (uint32_t)overlay.activeNodeIndex : 0
        selectionStart:intent.value.rangeStart16
        selectionEnd:intent.value.rangeStart16 + intent.value.rangeLength16
        formText:replacement ?: @"" nodeId:c.nodeId projectionVersion:c.installedSceneVersion
        resourceId:c.resourceId nodeKind:overlay.activeNodeKind];
    if (!queued || ctx.pendingInteractions.count >= kCjguiPendingInteractionCapacity) return NO;
    queued.bindingEpoch = c.bindingEpoch;
    queued.installedRangeNonce = c.nonce;
    queued.installedRangeOwnedInvalid = ownedInvalid;
    if (!ownedInvalid) queued.installedRangeIntent = intent;
    queued.inputProductionInvocation=ctx.callbackProductionInvocation;
    [ctx.pendingInteractions addObject:queued];
    CjguiOwnerPumpTicketNoteWork(ctx);
    return YES;
}

static BOOL CjguiInstalledRangeAckHasLaterTargetTextInput(CJGuiInternalSession *ctx,
    CjguiInternalInstalledRangeIntent intent) {
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        if (queued.nodeId != intent.nodeId || queued.resourceId != intent.resourceId) continue;
        if (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
            queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
            queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION) return YES;
    }
    return NO;
}

static void CjguiSettleInstalledRangeLocalEditForAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent intent) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !state || !state.localEditRecorded ||
        state.localEditGeneration == 0 || state.localEditProxy != overlay.inputProxy ||
        state.localEditBindingEpoch != intent.bindingEpoch ||
        state.localEditNodeId != intent.nodeId || state.localEditResourceId != intent.resourceId ||
        state.localEditNodeKind != overlay.activeNodeKind ||
        overlay.activeLocalEditGeneration != state.localEditGeneration ||
        overlay.activeLocalEditSettledGeneration == state.localEditGeneration ||
        overlay.activeLocalEditProxy != state.localEditProxy ||
        overlay.activeLocalEditBindingEpoch != state.localEditBindingEpoch ||
        overlay.activeLocalEditNodeId != state.localEditNodeId ||
        overlay.activeLocalEditResourceId != state.localEditResourceId ||
        overlay.activeLocalEditNodeKind != state.localEditNodeKind ||
        ctx.installedRangeLocalTailSequence != intent.seq ||
        ctx.installedRangeReservation || overlay.inputProxy.hasMarkedText ||
        overlay.compositionTerminalInFlight || overlay.activeTextRangeEditPending ||
        overlay.activeTextFallbackHasPendingEdit || CjguiInstalledRangeAckHasLaterTargetTextInput(ctx, intent))
        return;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!actual || ![actual isEqualToData:state.postBody]) return;
    // Selection is a separate owner ticket. A later caret/selection change does
    // not revoke this body's exact ACK and must not make its generation immortal.
    overlay.activeLocalEditSettledGeneration = state.localEditGeneration;
    CjguiScheduleAcceptedTextPaintWake(ctx);
}

static BOOL CjguiReserveInstalledRangeEdit(CJGuiInternalComposableSceneOverlay *overlay,
    NSRange range, NSString *replacementText) {
    CJGuiInternalSession *ctx = overlay.session;
    // Named attribution for the CAPTURE decision: if no reservation is made, the text change reaches
    // the Cangjie seam unclaimed and is refused as `installed_range_sideband_invalid`, which is the
    // keystroke-after-an-external-write failure. `CjguiInstalledRangeBasisMatchesActual` was verified
    // all-true at that moment, so the cause is one of these other conditions.
    if (getenv("CJGUI_INSTALLED_RANGE_TRACE")) {
        BOOL basisOk = CjguiInstalledRangeBasisMatchesActual(ctx, overlay);
        fprintf(stderr, "CJGUI_RESERVE_GATE basisOk=%d deltaEnabled=%d provisional=%d installActive=%d seqMax=%d\n",
            basisOk?1:0, (ctx&&ctx.rangeTextEditDeltaDeliveryEnabled)?1:0,
            (ctx&&ctx.installedRangeProvisional)?1:0, overlay?((overlay.sourceSelectionInstallActive)?1:0):-1,
            (ctx&&ctx.installedRangeNextSequence==UINT64_MAX)?1:0);
        fflush(stderr);
    }
    if (!CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !ctx.rangeTextEditDeltaDeliveryEnabled ||
        ctx.installedRangeProvisional || overlay.sourceSelectionInstallActive ||
        ctx.installedRangeNextSequence == UINT64_MAX) return NO;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    NSString *preString = overlay.inputProxy.string ?: @"";
    if (range.location > preString.length || NSMaxRange(range) > preString.length ||
        !NSEqualRanges(CjguiComposedSelection(preString, range.location, NSMaxRange(range)), range)) return NO;
    NSString *replacement = replacementText ?: @"";
    NSMutableString *postString = [preString mutableCopy];
    [postString replaceCharactersInRange:range withString:replacement];
    NSData *pre = [preString dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *insert = [replacement dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *post = [postString dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!pre || !insert || !post) return NO;
    uint64_t total = pre.length + insert.length + post.length;
    if (total > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY / 3u) return NO;
    uint64_t charged = total * 3u;
    if (ctx.installedRangeBytesUsed > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged ||
        ctx.installedRangeBytesReserved > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged - ctx.installedRangeBytesUsed ||
        CjguiPendingInteractionOccupancy(ctx) + CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS >
            kCjguiPendingInteractionCapacity) return NO;
    if (ctx.installedRangeReservation)
        CjguiRetireInstalledRangeReservation(ctx, ctx.installedRangeReservation);
    CjguiInstalledRangeIntentState *state = [CjguiInstalledRangeIntentState new];
    if (!state) return NO;
    state.caretInputBranch = ctx.materializingAfterCaretBranch;
    CjguiOriginalCommandKey *producer=ctx.interpretingOriginalCommandKey;
    if(producer.phase==1 && ctx.callbackProductionInvocation &&
        ctx.callbackProductionInvocation==ctx.materializationInvocation && producer.branch==state.caretInputBranch &&
        [producer.branch.result.body isEqualToData:pre]) {
        state.custodyProducer=producer;state.custodySource=producer.branch.result;
    }

    CjguiInternalInstalledRangeIntent value = {0};
    value.nonce = basis.candidate.nonce;
    if (basis.selectionTransferId) value.flags |= 2u; // owner choice required; prohibit legacy range mapping
    value.rendererSessionGeneration = basis.candidate.rendererSessionGeneration;
    value.windowInstanceToken = basis.candidate.windowInstanceToken;
    value.bindingEpoch = basis.candidate.bindingEpoch;
    value.contextEpoch = basis.candidate.contextEpoch;
    value.mirrorRevision = basis.candidate.mirrorRevision;
    value.ownerVersion = basis.candidate.ownerVersion;
    value.installedSceneVersion = basis.candidate.installedSceneVersion;
    value.nodeId = basis.candidate.nodeId;
    value.resourceId = basis.candidate.resourceId;
    value.sourceStartByte = basis.candidate.sourceStartByte;
    value.sourceEndByte = basis.candidate.sourceEndByte;
    value.proxyGeneration = basis.proxyGeneration;
    value.selectionRevision = overlay.installedRangeSelectionRevision;
    value.seq = ++ctx.installedRangeNextSequence;
    value.previousSeq = ctx.installedRangeLocalTailSequence;
    value.observedAckSeq = ctx.installedRangeObservedAckSequence;
    value.observedAckVersion = ctx.installedRangeObservedAckVersion;
    if (ctx.installedWholeChoiceNonce &&
        ctx.installedWholeChoiceRevision == overlay.installedRangeSelectionRevision &&
        ctx.installedWholeChoicePrevious == ctx.installedRangeLocalTailSequence &&
        range.location == 0 && range.length == preString.length) {
        value.wholeChoiceNonce = ctx.installedWholeChoiceNonce;
        value.wholeChoicePreviousSeq = ctx.installedWholeChoicePrevious;
    }
    value.rangeStart16 = (uint32_t)range.location;
    value.rangeLength16 = (uint32_t)range.length;
    NSRange actualSelection = overlay.inputProxy.selectedRange;
    if (actualSelection.location == NSNotFound || NSMaxRange(actualSelection) > preString.length ||
        actualSelection.location > UINT32_MAX || NSMaxRange(actualSelection) > UINT32_MAX) return NO;
    value.selectionStart16 = (uint32_t)actualSelection.location;
    value.selectionEnd16 = (uint32_t)NSMaxRange(actualSelection);
    value.preBodyUtf8Length = (uint32_t)pre.length;
    value.replacementUtf8Length = (uint32_t)insert.length;
    value.postBodyUtf8Length = (uint32_t)post.length;
    state.value = value;
    state.preBody = pre; state.replacement = insert; state.postBody = post;
    state.chargedBytes = charged;
    state.reservedSlots = CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS;
    ctx.installedRangeBytesReserved += charged;
    ctx.installedRangeSlotsReserved += state.reservedSlots;
    ctx.installedRangeReservation = state;
    return YES;
}

typedef NS_ENUM(NSInteger, CjguiOwnerFirstPasteOutcome) {
    CjguiOwnerFirstPasteNotApplicable,
    CjguiOwnerFirstPasteEnqueued,
    CjguiOwnerFirstPasteRefused,
    CjguiOwnerFirstPasteBudgetRefused
};

static CjguiOwnerFirstPasteOutcome CjguiRefusePlainPasteCapacity(
    CJGuiInternalSession *ctx, CjguiInstalledRangeState *basis) {
    if (ctx.ownedTextSourceNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        ctx.ownedTextSourceResourceId > 0 && ctx.selectionReceiptTransferId == basis.selectionTransferId &&
        ctx.selectionReceiptSceneVersion == basis.candidate.installedSceneVersion &&
        ctx.selectionReceiptBindingEpoch == basis.candidate.bindingEpoch &&
        ctx.selectionReceiptOwnerVersion == ctx.installedRangeObservedAckVersion) {
        CjguiInternalRendererComposableDataTransferItem target = {0};
        target.nodeId = basis.candidate.nodeId;
        target.resourceId = basis.candidate.resourceId;
        target.nodeKind = basis.proxyNodeKind;
        target.projectionVersion = ctx.composableSceneVersion;
        target.bindingEpoch = basis.candidate.bindingEpoch;
        target.expectedOwnerVersion = ctx.installedRangeObservedAckVersion;
        BOOL delivered = [ctx.transfers enqueueOwnedTextPasteCapacityRefusal:target
            sourceResourceId:ctx.ownedTextSourceResourceId];
        if (getenv("CJGUI_TRACE_IME_PUMP"))
            fprintf(stderr, "CJGUI_OWNER_FIRST_PASTE phase=capacity_notice transfer=%llu owner=%lld queued=%d\n",
                (unsigned long long)basis.selectionTransferId, (long long)target.expectedOwnerVersion, delivered);
    }
    return CjguiOwnerFirstPasteBudgetRefused;
}

// Source-owned paste keeps the installed adapter's actual A unchanged.
static CjguiOwnerFirstPasteOutcome CjguiQueueOwnerFirstPlainPaste(
    CJGuiInternalComposableSceneOverlay *overlay, NSString *insert) {
    CJGuiInternalSession *ctx = overlay.session;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!insert.length || !basis.hasReceipt || !basis.selectionTransferId ||
        basis.proxyNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay))
        return CjguiOwnerFirstPasteNotApplicable;

    NSString *actual = overlay.inputProxy.string ?: @"";
    NSRange range = overlay.inputProxy.selectedRange;
    if (range.location == NSNotFound || range.location > actual.length ||
        range.length > actual.length - range.location) return CjguiOwnerFirstPasteRefused;
    NSUInteger oldBytes = [actual lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSUInteger removedBytes = [[actual substringWithRange:range] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSUInteger insertedBytes = [insert lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (oldBytes > 65536u || oldBytes < removedBytes) return CjguiOwnerFirstPasteRefused;
    if (insertedBytes <= 65536u - (oldBytes - removedBytes)) return CjguiOwnerFirstPasteNotApplicable;
    if (!ctx.window.isKeyWindow || overlay.applyingProjection || ctx.installedRangeReservation ||
        ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed) ||
        ctx.selectionTransferId) return CjguiOwnerFirstPasteRefused;
    // Same before + insertion + projected post bound used by kind 51.
    // Premark only arithmetic capacity refusal; other admission errors have
    // a different cause. Do not allocate the rejected post.
    uint64_t stableBytes = oldBytes + oldBytes - removedBytes;
    uint64_t byteLimit = CJGUI_INSTALLED_RANGE_BYTE_CAPACITY / 3u;
    if (stableBytes > byteLimit || insertedBytes > (byteLimit - stableBytes) / 2u)
        return CjguiRefusePlainPasteCapacity(ctx, basis);
    uint64_t charged = (stableBytes + 2u * insertedBytes) * 3u;
    if (ctx.installedRangeBytesUsed > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged ||
        ctx.installedRangeBytesReserved > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged - ctx.installedRangeBytesUsed)
        return CjguiRefusePlainPasteCapacity(ctx, basis);
    if (!CjguiReserveInstalledRangeEdit(overlay, range, insert)) return CjguiOwnerFirstPasteRefused;

    CjguiInstalledRangeIntentState *state = ctx.installedRangeReservation;
    CjguiCaretInputSnapshot *source = CjguiCaptureCaretInputSnapshot(ctx);
    if (!source || ctx.activeCaretNavigation ||
        (ctx.caretInputBranch.valid &&
         ctx.caretInputBranch.lastProducedSequence != ctx.caretInputBranch.settledSequence)) {
        CjguiRetireInstalledRangeReservation(ctx, state);
        return CjguiOwnerFirstPasteRefused;
    }
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        if (queued.afterCaretTextInput || queued.originalCommandKey) {
            CjguiRetireInstalledRangeReservation(ctx, state);
            return CjguiOwnerFirstPasteRefused;
        }
    }
    CjguiCaretInputBranch *branch = [CjguiCaretInputBranch new];
    branch.origin = source;
    branch.result = source;
    branch.settledSequence = ctx.lastVerticalInputSequence;
    branch.lastProducedSequence = branch.settledSequence;
    branch.valid = YES;
    state.caretInputBranch = branch;
    CjguiInternalInstalledRangeIntent intent = state.value;
    intent.flags |= kCjguiInstalledRangeOwnerFirstPaste;
    state.value = intent;
    NSData *pre = [actual dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (![pre isEqualToData:basis.sourceUtf8] || ![state.preBody isEqualToData:pre] ||
        !CjguiEnqueueInstalledRangeInteraction(ctx, state, NO)) {
        CjguiRetireInstalledRangeReservation(ctx, state);
        return CjguiOwnerFirstPasteRefused;
    }
    uint64_t charge = state.chargedBytes;
    CjguiRetireInstalledRangeReservation(ctx, state);
    ctx.installedRangeBytesUsed += charge;
    ctx.installedRangeLocalTailSequence = intent.seq;
    ctx.caretInputBranch = branch;
    if (intent.wholeChoiceNonce == ctx.installedWholeChoiceNonce) ctx.installedWholeChoiceNonce = 0;
    CjguiCancelSourceProxyPreparation(ctx);
    if (getenv("CJGUI_TRACE_IME_PUMP"))
        fprintf(stderr, "CJGUI_OWNER_FIRST_PASTE phase=enqueued transfer=%llu seq=%llu pre=%u insert=%u projected=%u\n",
            (unsigned long long)intent.nonce, (unsigned long long)intent.seq,
            intent.preBodyUtf8Length, intent.replacementUtf8Length, intent.postBodyUtf8Length);
    return CjguiOwnerFirstPasteEnqueued;
}

static BOOL CjguiCompleteInstalledRangeReservation(CJGuiInternalComposableSceneOverlay *overlay) {
    CJGuiInternalSession *ctx = overlay.session;
    CjguiInstalledRangeIntentState *state = ctx.installedRangeReservation;
    if (!state) return NO;
    uint64_t reservedBytes = state.chargedBytes;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight) {
        // A composition is represented only by its kind-52 lifecycle. The
        // ordinary shouldChange reservation must not leak a second kind-51.
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiRetireInstalledRangeReservation(ctx, state);
        overlay.installedRangeSuppressSelectionPending = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ overlay.installedRangeSuppressSelectionPending = NO; });
        return YES;
    }
    if (actual && [actual isEqualToData:state.preBody] && !state.value.wholeChoiceNonce) {
        CjguiRetireInstalledRangeReservation(ctx, state);
        return YES;
    }
    // `textDidChange` can run after a projection removed the target from the
    // visible node array. The reservation still names the real proxy mutation,
    // so record its generation here, before the later legacy active-node lookup.
    if (!overlay.applyingProjection && state.value.seq != 0) {
        [overlay recordActiveLocalEdit];
        state.localEditProxy = overlay.inputProxy;
        state.localEditGeneration = overlay.activeLocalEditGeneration;
        state.localEditBindingEpoch = state.value.bindingEpoch;
        state.localEditNodeId = state.value.nodeId;
        state.localEditResourceId = state.value.resourceId;
        state.localEditNodeKind = overlay.activeNodeKind;
        state.localEditRecorded = YES;
    }
    BOOL exact = CjguiInstalledRangeBasisMatchesActual(ctx, overlay) && actual &&
        [actual isEqualToData:state.postBody] && !overlay.inputProxy.hasMarkedText &&
        !overlay.compositionTerminalInFlight && !overlay.applyingProjection;
    if (exact) {
        if (!CjguiEnqueueInstalledRangeInteraction(ctx, state, NO)) exact = NO;
    }
    if (!exact) {
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiInternalInstalledRangeIntent invalidValue = state.value;
        invalidValue.flags |= 1u;
        state.value = invalidValue;
        state.preBody = [NSData data]; state.replacement = [NSData data]; state.postBody = [NSData data];
        invalidValue.preBodyUtf8Length = 0; invalidValue.replacementUtf8Length = 0;
        invalidValue.postBodyUtf8Length = 0; state.value = invalidValue;
        state.chargedBytes = 0; state.settled = YES;
        // The slot was reserved before AppKit mutated storage. This marker
        // keeps an unprovable owned kind-51 from entering the legacy route.
        (void)CjguiEnqueueInstalledRangeInteraction(ctx, state, YES);
    } else {
        ctx.installedRangeBytesUsed += state.chargedBytes;
        ctx.installedRangeLocalTailSequence = state.value.seq;
    }
    if (state.value.wholeChoiceNonce == ctx.installedWholeChoiceNonce)
        ctx.installedWholeChoiceNonce = 0;
    uint32_t slots = state.reservedSlots;
    ctx.installedRangeBytesReserved = ctx.installedRangeBytesReserved >= reservedBytes
        ? ctx.installedRangeBytesReserved - reservedBytes : 0;
    ctx.installedRangeSlotsReserved = ctx.installedRangeSlotsReserved >= slots
        ? ctx.installedRangeSlotsReserved - slots : 0;
    ctx.installedRangeReservation = nil;
    CjguiCancelSourceProxyPreparation(ctx);
    overlay.installedRangeSuppressSelectionPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        overlay.installedRangeSuppressSelectionPending = NO;
    });
    return YES;
}

static void CjguiExpireUncompletedInstalledRangeReservation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeIntentState *state) {
    if (!ctx || !overlay || !state || ctx.installedRangeReservation != state) return;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    BOOL mutated = !actual || ![actual isEqualToData:state.preBody];
    if (mutated) {
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiRetireInstalledRangeReservation(ctx, state);
        state.chargedBytes = 0;
        state.preBody = [NSData data]; state.replacement = [NSData data]; state.postBody = [NSData data];
        CjguiInternalInstalledRangeIntent invalidValue = state.value;
        invalidValue.flags |= 1u;
        invalidValue.preBodyUtf8Length = 0; invalidValue.replacementUtf8Length = 0;
        invalidValue.postBodyUtf8Length = 0;
        state.value = invalidValue;
        (void)CjguiEnqueueInstalledRangeInteraction(ctx, state, YES);
    } else {
        CjguiRetireInstalledRangeReservation(ctx, state);
    }
}

static void CjguiCancelInstalledRangeCandidateForInput(CJGuiInternalSession *ctx) {
    CjguiInstalledRangeState *candidate = ctx.installedRangeCandidate;
    if (!candidate) return;
    uint64_t bytes = CjguiInstalledRangeStateBytes(candidate);
    ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
        ? ctx.installedRangeBytesUsed - bytes : 0;
    ctx.installedRangeCandidate = nil;
    // An edit against the still-installed old adapter invalidates only the
    // pending source candidate. Keep the active basis and its FIFO identity.
    if (ctx.installedRangeBasis) CjguiMarkInstalledRangeSourceParked(ctx, NO);
}


// The focused input's staged static candidate is never drawn this turn: the
// active TextKit refresh that the same commit triggers owns the visible body.
// Only a real text input is continued by that refresh. A focused tab title or
// button has no caret, selection or marked text, so its static candidate must
// still rasterize here — skipping it left a same-commit label or textColor
// change rendering the previous texture.
static BOOL CjguiStagedNodeIsFocusedInput(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    if (!ctx || !node) return NO;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !CjguiComposableNodeIsTextInput(overlay.activeNodeKind)) return NO;
    if (overlay.sourceInputParked) return NO;
    // E's static candidate must not depend on installing a different live
    // body during projection admission. Its own graph is prepared instead.
    if (CjguiSourceInstallPending(ctx) &&
        node.node.nodeId == ctx.ownedTextSessionNodeId &&
        node.node.resourceId == ctx.ownedTextSessionResourceId &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        !node.node.preservesActiveLocalText &&
        (![node.value isEqualToString:overlay.inputProxy.string ?: @""] ||
         ![(node.styleRunsSignature ?: @"") isEqualToString:overlay.activeTextRunsSignature ?: @""]))
        return NO;
    return node.node.nodeId == overlay.activeNodeId &&
        node.node.resourceId == overlay.activeNodeResourceId &&
        node.node.nodeKind == overlay.activeNodeKind;
}

// Opt-in, one private test field, change-only and capped. This correlates the
// existing commit/overlay/active/encode seams without introducing a UI state.
static void CjguiTraceSingleLinePlacement(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, unsigned phase) {
    if (!getenv("CJGUI_SINGLE_LINE_PLACEMENT_TRACE") || !ctx || !node || phase>3 ||
        ![node.semanticId isEqualToString:@"field-label"]) return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *cn=nil,*vn=nil,*on=nil;
    for(CJGuiInternalComposableSceneNode *n in ctx.composableNodes)if(n.node.nodeId==node.node.nodeId){cn=n;break;}
    for(CJGuiInternalComposableSceneNode *n in ctx.view.composableNodes)if(n.node.nodeId==node.node.nodeId){vn=n;break;}
    for(CJGuiInternalComposableSceneNode *n in o.nodes)if(n.node.nodeId==node.node.nodeId){on=n;break;}
    CGFloat scale=MAX(1.0,[ctx.view currentBackingScale]);
    NSString *proxy=o.inputProxy.string ?: @"",*body=node.value ?: @"";
    NSString *display=CjguiComposableGpuTextValueWithActiveValue(node,proxy);
    NSRect coverage=CjguiComposableTextTextureRectForNodeWithText(node,display);
    uint64_t bytes=0;NSArray *tiles=CjguiPlanComposableTextTiles(coverage,CjguiComposableTextNodeLayoutRect(node),scale,&bytes);
    NSString *key=CjguiComposableTextTextureKey(node,scale,scale,display,coverage);
    BOOL covered=CjguiComposableTextTilesAlreadyCovered(node,key,tiles,scale);
    id texture=node.textTexture ?: node.textTileTextures.firstObject;
    NSString *placement=[NSString stringWithFormat:@"rect=%.1f,%.1f,%.1f,%.1f translate=%.2f,%.2f clip=%.1f,%.1f,%.1f,%.1f alpha=%.2f texture=%p texRect=%@ origin=%@ covered=%d proxy=%@ body=%@ active=%llu failed=%d",
        (double)node.node.x,(double)node.node.y,(double)node.node.width,(double)node.node.height,
        (double)node.geometry.translateX,(double)node.geometry.translateY,
        (double)node.node.clipX,(double)node.node.clipY,(double)node.node.clipWidth,(double)node.node.clipHeight,
        (double)node.node.textAlpha,(__bridge void *)texture,
        NSStringFromRect(node.textTextureRect),NSStringFromPoint(node.textTileLayoutOrigin),covered,
        [proxy substringToIndex:MIN(80,proxy.length)],[body substringToIndex:MIN(80,body.length)],
        (unsigned long long)o.activeNodeId,o.activeTextTexturePreparationFailed];
    NSString *facts=[NSString stringWithFormat:@"scene=%llu node=%llu object=%p ctx=%p view=%p overlay=%p activeScene=%llu %@",
        (unsigned long long)node.node.projectionVersion,(unsigned long long)node.node.nodeId,
        (__bridge void *)node,(__bridge void *)cn,(__bridge void *)vn,(__bridge void *)on,
        (unsigned long long)o.activeProjectionVersion,placement];
    static _Atomic(uint64_t) previous[4];static _Atomic(uint32_t) count;
    // Scene/object replacement alone is not a new placement. Keep the trace
    // available for the final resize/scroll rather than spending it on idle ACKs.
    uint64_t signature=(uint64_t)placement.hash;
    if(atomic_exchange_explicit(&previous[phase],signature,memory_order_relaxed)==signature)return;
    if(atomic_fetch_add_explicit(&count,1,memory_order_relaxed)>=512)return;
    fprintf(stderr,"CJGUI_SINGLE_LINE_PLACEMENT phase=%u %s\n",phase,facts.UTF8String);
}

// Resolve the CURRENT scene index of one node identity. The composition
// snapshot stores identity, never an index: a reconfigured scene may reorder
// nodes, and a stale index would silently address a different control.
static NSInteger CjguiIndexOfComposableNodeIdentity(CJGuiInternalComposableSceneOverlay *overlay,
                                                    uint64_t nodeId, int64_t resourceId,
                                                    uint32_t nodeKind) {
    if (!overlay || nodeId == 0) return NSNotFound;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId == nodeId && node.node.resourceId == resourceId &&
            node.node.nodeKind == nodeKind) {
            return node.index;
        }
    }
    return NSNotFound;
}

static void CjguiRecordSourceCompositionCommit(CJGuiInternalComposableInputProxy *proxy,
    CJGuiInternalQueuedInteraction *terminal) {
    CJGuiInternalComposableSceneOverlay *o=proxy.composableOverlay;
    CJGuiInternalSession *ctx=o.session;
    CjguiCaretInputSnapshot *a=proxy.compositionSourceBefore;
    if(!terminal || !a || proxy.compositionSourceChoiceEpoch!=ctx.sourceCompositionChoiceEpoch ||
        !CjguiSourceCompositionMatchesActual(proxy) || proxy.hasMarkedText || o.compositionTerminalInFlight ||
        !ctx.window.isKeyWindow || a.candidate.nonce!=ctx.selectionReceiptTransferId ||
        a.acceptedVersion!=ctx.selectionReceiptOwnerVersion || ctx.selectionReceiptOwnerRevision<0 ||
        terminal.nodeId!=a.candidate.nodeId || terminal.resourceId!=a.candidate.resourceId ||
        terminal.nodeKind!=a.nodeKind || terminal.bindingEpoch!=a.candidate.bindingEpoch)return;
    NSString *base=proxy.compositionBaseString;
    NSString *insert=terminal.formText;
    NSString *actual=proxy.string;
    NSRange chosen=a.selection;
    NSRange post=proxy.selectedRange;
    if(!base || chosen.location>base.length || chosen.length>base.length-chosen.location ||
        !NSEqualRanges(post,NSMakeRange(chosen.location+insert.length,0)) ||
        ![[base stringByReplacingCharactersInRange:chosen withString:insert] isEqualToString:actual])return;
    uint64_t charge=a.body.length+[actual lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge)return;
    CjguiOriginalCommandKey *producer=ctx.interpretingOriginalCommandKey;
    if(producer.phase!=1 || !terminal.inputProductionInvocation ||
        terminal.inputProductionInvocation!=ctx.materializationInvocation)producer=nil;
    CjguiSourceCompositionCommit *old=ctx.sourceCompositionContinuation;
    if(old && (!producer || producer.sourceCompositionCommit!=old)) {
        if(old.handoff.valid && !old.handoff.completed)return;
        CjguiRetireSourceCompositionCommit(ctx,old,"source_composition_new_terminal");
    }
    CjguiSourceCompositionCommit *commit=[CjguiSourceCompositionCommit new];
    commit.terminal=terminal;commit.producer=producer;commit.host=o.inputHost;commit.window=ctx.window;
    commit.before=a;commit.postBody=actual;commit.postSelection=post;
    commit.composition=terminal.compositionId;commit.choiceEpoch=ctx.sourceCompositionChoiceEpoch;
    commit.receiptOwnerRevision=ctx.selectionReceiptOwnerRevision;
    commit.receiptNativeRevision=ctx.selectionReceiptNativeRevision;
    commit.postNativeRevision=o.installedRangeSelectionRevision;commit.chargedBytes=charge;commit.valid=YES;
    terminal.sourceCompositionCommit=commit;ctx.sourceCompositionContinuation=commit;
    ctx.retainedAfterCaretInputBytes+=charge;
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_SOURCE_COMPOSITION_CUSTODY phase=terminal id=%llu transfer=%llu binding=%llu local=%lu:%lu post=%lu:%lu mono_ns=%llu\n",
        (unsigned long long)commit.composition,(unsigned long long)a.candidate.nonce,
        (unsigned long long)a.candidate.bindingEpoch,(unsigned long)chosen.location,(unsigned long)NSMaxRange(chosen),
        (unsigned long)post.location,(unsigned long)NSMaxRange(post),(unsigned long long)CjguiOwnerTraceNanoseconds());
}

// Emit one phase of the composition this proxy currently tracks. Ranges are
// forwarded in the proxy's own UTF-16 coordinates; NSNotFound is converted
// explicitly (never through NSUInteger overflow). A missing node identity means
// the intent has no target left and must not be re-addressed by index.
static BOOL CjguiEmitProxyCompositionPhase(CJGuiInternalComposableInputProxy *proxy, uint32_t phase,
                                           NSString *text, NSRange inner, NSRange replacement,
                                           NSRange marked) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *session = overlay.session;
    if (!session) return NO;
    NSInteger nodeIndex = CjguiIndexOfComposableNodeIdentity(overlay, proxy.compositionSessionNodeId,
                                                             proxy.compositionSessionResourceId,
                                                             proxy.compositionSessionNodeKind);
    if (nodeIndex == NSNotFound || nodeIndex < 0) return NO;
    CJGuiInternalQueuedInteraction *terminal=CjguiEnqueueCompositionPhase(session, phase, (uint32_t)nodeIndex, text, inner,
        replacement.location == NSNotFound ? -1 : (int64_t)replacement.location,
        replacement.location == NSNotFound ? 0 : (int64_t)replacement.length,
        marked.location == NSNotFound ? -1 : (int64_t)marked.location,
        marked.location == NSNotFound ? 0 : (int64_t)marked.length,
        proxy.compositionSessionId, proxy.compositionSessionEpoch);
    if(phase==CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT) {
        CjguiRecordSourceCompositionCommit(proxy,terminal);
        CjguiPointerPresentationEpisode *old=session.pointerPresentationEpisode;
        CjguiPointerTerminalCustody *t=old ? old.pointer : session.pointerTerminalCustody;
        CjguiCaretInputSnapshot *source=t.markedSource;
        BOOL fromMove=terminal && terminal.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            t && t.window==session.window && t.generation==session.sessionGeneration &&
            t.markedMove && t.markedMoveSequence==t.markedMove.pointerStreamLastSequence &&
            t.markedCompositionId==terminal.compositionId && t.markedHost==overlay.inputHost &&
            source && source.proxy==proxy && source.candidate.bindingEpoch==terminal.bindingEpoch &&
            source.candidate.nodeId==terminal.nodeId && source.candidate.resourceId==terminal.resourceId &&
            source.nodeKind==terminal.nodeKind;
        CjguiPresentationCompositionSource *direct=fromMove ? nil :
            CjguiDirectPresentationSourceForTerminal(session,proxy,terminal);
        if((fromMove || direct) && (!old || old.presentationReady || old.presentationRefused)) {
            CjguiPointerPresentationEpisode *episode=[CjguiPointerPresentationEpisode new];
            episode.pointer=fromMove ? t : nil;episode.directSource=direct;
            episode.presentationTerminal=terminal;
            if(direct)source=direct.selection;
            episode.presentationWindow=source.candidate.windowInstanceToken;
            session.pointerPresentationEpisode=episode;
            if(direct && getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_PRESENTATION_CUSTODY phase=terminal origin=installed_text composition=%llu transfer=%llu version=%lld mono_ns=%llu\n",
                (unsigned long long)terminal.compositionId,(unsigned long long)source.candidate.nonce,
                (long long)source.acceptedVersion,(unsigned long long)CjguiOwnerTraceNanoseconds());
        }
    }
    return terminal!=nil;
}

// Opt-in scalar input observations, bounded per process. They never fetch an
// event, mutate a window/press, request a frame, or claim physical display time.
static void CjguiTraceWindowInputGeometry(CJGuiInternalSession *session, const char *phase, NSEvent *event) {
    if (!session || getenv("CJGUI_TRACE_POINTER_GEOMETRY") == NULL) return;
    static uint32_t count = 0, skippedCount = 0;
    if (strcmp(phase, "owner_skip") == 0) {
        if (skippedCount >= 64) return;
        skippedCount += 1;
    }
    if (count >= 512) return;
    count += 1;
    NSRect frame = session.window.frame;
    BOOL mouseEvent = event && (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeLeftMouseUp ||
        event.type == NSEventTypeLeftMouseDragged || event.type == NSEventTypeMouseMoved ||
        event.type == NSEventTypeRightMouseDown || event.type == NSEventTypeRightMouseUp ||
        event.type == NSEventTypeRightMouseDragged || event.type == NSEventTypeOtherMouseDown ||
        event.type == NSEventTypeOtherMouseUp || event.type == NSEventTypeOtherMouseDragged);
    NSPoint point = mouseEvent ? event.locationInWindow : NSZeroPoint;
    NSPoint actualPoint = session.window.mouseLocationOutsideOfEventStream;
    NSPoint globalPoint = NSEvent.mouseLocation;
    NSString *runloopMode = NSRunLoop.currentRunLoop.currentMode;
    fprintf(stderr, "CJGUI_POINTER_GEOMETRY mono_ns=%llu sample=%u phase=%s session=%llu scene=%llu resize=%llu "
        "in_live=%d view_live=%d type=%lu pressed=%llu sequence=%llu pending=%lu "
        "point_window=%.3f,%.3f frame_cocoa=%.3f,%.3f,%.3f,%.3f "
        "event_window=%ld target_window=%ld event_number=%ld click_count=%ld pressure=%.3f "
        "buttons=%llu actual_window=%.3f,%.3f actual_global_cocoa=%.3f,%.3f runloop=%s\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(), count, phase, (unsigned long long)session.rendererSessionToken,
        (unsigned long long)session.composableSceneVersion, (unsigned long long)session.resizeVersion,
        session.window.inLiveResize ? 1 : 0, session.view.inLiveResize ? 1 : 0,
        (unsigned long)(event ? event.type : 0),
        (unsigned long long)session.composableSceneOverlay.pressedNodeId,
        (unsigned long long)session.composableSceneOverlay.pressedSequence,
        (unsigned long)session.pendingInteractions.count, point.x, point.y,
        frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
        (long)(event ? event.windowNumber : 0), (long)session.window.windowNumber,
        (long)(mouseEvent ? event.eventNumber : 0), (long)(mouseEvent ? event.clickCount : 0),
        mouseEvent ? event.pressure : 0.0, (unsigned long long)NSEvent.pressedMouseButtons,
        actualPoint.x, actualPoint.y, globalPoint.x, globalPoint.y,
        runloopMode ? runloopMode.UTF8String : "none");
}

static NSDictionary *CjguiCapturePrivateFields(id object, NSArray<NSString *> *keys);
static void CjguiRestorePrivateFields(id object, NSDictionary *values);
static NSArray<NSString *> *CjguiSourceProxyOverlayKeys(void);

enum { kCjguiSelectionTransferRetainedInputCapacity = 64,
       kCjguiSelectionTransferRetainedInputByteCapacity = 4 * 1024 * 1024 };

static NSInteger CjguiSelectionTransferFindNodeIndex(CJGuiInternalComposableSceneOverlay *overlay,
    uint64_t nodeId, uint64_t projectionVersion, int64_t resourceId, uint32_t nodeKind) {
    if (!overlay || !nodeId) return NSNotFound;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId == nodeId && node.node.projectionVersion == projectionVersion &&
            node.node.resourceId == resourceId && node.node.nodeKind == nodeKind) return (NSInteger)node.index;
    }
    return NSNotFound;
}
