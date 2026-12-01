// Publish accepted caret and selection geometry with exact origin checks.

// Diagnostic projection of the same current association. Checks the frozen
// installation again at the actual frame boundary; no historical frame search.
static void CjguiTraceAcceptedCaretInstalledLink(CJGuiInternalSession *ctx, uint64_t frame) {
    if (!CjguiOwnerFormattedProjectionEnabled() || !ctx || !ctx.rendererSessionToken ||
        ctx.rendererSessionToken>kCjguiSessionCapacity) return;
    CjguiCandidateCaretProjection *caret=ctx.acceptedCaretProjection;
    CJGuiInternalComposableSceneNode *node=CjguiCaretPrefixAcceptedNode(ctx,caret.originSnapshot);
    if (!node || caret.originReceipt.length!=16*sizeof(int64_t)) return;
    pthread_mutex_lock(&gCjguiAcceptedCaretValueLock);
    CjguiAcceptedCaretValue value=gCjguiAcceptedCaretValues[ctx.rendererSessionToken-1];
    pthread_mutex_unlock(&gCjguiAcceptedCaretValueLock);
    const int64_t *o=caret.originReceipt.bytes;
    if (!value.valid || value.scene!=ctx.composableSceneVersion || value.node!=node.node.nodeId ||
        value.meta[12]!=(uint64_t)o[0]) return;
    fprintf(stderr,"CJGUI_ACCEPTED_CARET_INSTALLED_LINK mono_ns=%llu session=%llu renderer_generation=%llu window_instance=%llu "
        "transfer=%llu origin_scene=%llu origin_projection=%llu scene=%llu projection=%llu frame=%llu "
        "node=%llu resource=%lld binding=%llu proxy_generation=%llu selection_revision=%llu "
        "owner_version=%lld owner_revision=%lld context_epoch=%llu mirror_revision=%llu "
        "source_anchor=%llu source_focus=%llu layout_lease=%llu stop=%llu affinity=%llu "
        "mapping_preserved=1 direction_preserved=1 complete=1\n",
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),(unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)value.generation,(unsigned long long)o[2],(unsigned long long)o[0],
        (unsigned long long)o[4],(unsigned long long)o[5],(unsigned long long)value.scene,
        (unsigned long long)node.node.projectionVersion,(unsigned long long)frame,(unsigned long long)value.node,
        (long long)o[7],(unsigned long long)o[3],(unsigned long long)o[9],(unsigned long long)o[10],
        (long long)o[11],(long long)o[12],(unsigned long long)value.semantic[2],(unsigned long long)value.semantic[3],
        (unsigned long long)value.semantic[10],(unsigned long long)value.semantic[11],
        (unsigned long long)value.meta[5],(unsigned long long)value.meta[6],(unsigned long long)value.affinity);
}

CjguiInternalRendererStatus cjgui_internal_renderer_accepted_caret_value(
    uint64_t session, uint64_t generation, uint64_t scene, int64_t node, int64_t byte,
    uint32_t affinity, const uint64_t *semantic, uint64_t *meta, double *rect) {
    if (!meta || !rect) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(meta,0,16*sizeof(uint64_t)); memset(rect,0,8*sizeof(double));
    if (!session || session>kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    uint64_t live=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session-1],memory_order_acquire);
    if (!generation || live!=generation) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    pthread_mutex_lock(&gCjguiAcceptedCaretValueLock);
    CjguiAcceptedCaretValue value=gCjguiAcceptedCaretValues[session-1];
    pthread_mutex_unlock(&gCjguiAcceptedCaretValueLock);
    if (!value.valid || value.generation!=generation || value.scene!=scene || value.node!=(uint64_t)node ||
        value.byte!=(uint64_t)byte || value.affinity!=affinity ||
        (semantic && (!value.hasSemantic || memcmp(value.semantic,semantic,sizeof(value.semantic)))))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    CjguiViewportSnapshotEntry viewport=gCjguiViewportSnapshots[session-1];
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    if (viewport.valid && viewport.sessionGeneration==generation && viewport.value.resizeVersion!=value.resize)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session-1],memory_order_acquire)!=generation)
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    memcpy(meta,value.meta,sizeof(value.meta));memcpy(rect,value.rect,sizeof(value.rect));
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_candidate_caret(uint64_t session,
    uint64_t preparationId, uint64_t sceneVersion, uint8_t present,
    int64_t nodeId, int64_t localByte, uint32_t affinity) {
    if (present > 1 || (present && (nodeId <= 0 || localByte < 0 || affinity > 2)))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCandidateCaretProjection *value = [CjguiCandidateCaretProjection new];
        value.present = present != 0; value.usesByteOffset = YES;
        value.nodeId = nodeId; value.localByte = localByte; value.affinity = affinity;
        if (preparationId) {
            CjguiComposablePreparation *p = ctx.composablePreparation;
            if (!p || p.preparationId != preparationId || p.projectionVersion != sceneVersion || p.ready)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            p.caretProjection = value;
        } else {
            if (ctx.stagedComposableSceneVersion != sceneVersion) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            ctx.stagedCaretProjection = value;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiBindActualCaretOrigin(CJGuiInternalSession *ctx,
    CjguiCandidateCaretProjection *value, NSData *origin) {
    value.originSnapshot=nil;value.originReceipt=nil;
    if (!value.present || value.semanticIdentity.length!=12*sizeof(uint64_t) ||
        origin.length!=16*sizeof(int64_t)) return NO;
    const int64_t *o=origin.bytes;
    NSData *frozen=value.semanticIdentity;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CjguiCaretInputSnapshot *snapshot=origin ? CjguiCaptureCaretInputSnapshot(ctx) : nil;
    const uint64_t *key=frozen.bytes;
    NSString *text=snapshot ? [[NSString alloc] initWithData:snapshot.body encoding:NSUTF8StringEncoding] : nil;
    BOOL focusMatches=text && o[13]>=0 && o[14]>=0 && (uint64_t)o[14]<=text.length &&
        value.localByte==(int64_t)[[text substringToIndex:(NSUInteger)o[14]] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (snapshot && value.nodeId==(int64_t)basis.candidate.nodeId && focusMatches && o[15]==1 && o[0]>0 && o[12]>=0 &&
        key[0]==basis.candidate.windowInstanceToken && key[1]==basis.candidate.bindingEpoch &&
        key[2]==basis.candidate.contextEpoch && key[3]==basis.candidate.mirrorRevision &&
        (int64_t)key[4]==basis.candidate.ownerVersion && key[5]==key[4] && key[8]==key[4] &&
        (int64_t)key[6]==o[12] && (int64_t)key[9]==o[12] &&
        (uint64_t)o[0]==basis.selectionTransferId &&
        (uint64_t)o[1]==ctx.sessionGeneration && (uint64_t)o[2]==basis.candidate.windowInstanceToken &&
        (uint64_t)o[3]==basis.candidate.bindingEpoch && (uint64_t)o[4]==basis.candidate.installedSceneVersion &&
        (uint64_t)o[5]==basis.installedProjectionVersion && (uint64_t)o[6]==basis.candidate.nodeId &&
        o[7]==basis.candidate.resourceId && (uint32_t)o[8]==basis.proxyNodeKind &&
        (uint64_t)o[9]==basis.proxyGeneration && (uint64_t)o[10]==basis.selectionRevision &&
        o[11]==basis.candidate.ownerVersion && o[12]==ctx.selectionReceiptOwnerRevision &&
        MIN(o[13],o[14])==(int64_t)snapshot.selection.location &&
        MAX(o[13],o[14])==(int64_t)NSMaxRange(snapshot.selection) &&
        CjguiCaretSnapshotMatchesActual(ctx,snapshot)) {
        value.originSnapshot=snapshot;value.originReceipt=origin;
        return YES;
    }
    return NO;
}

static void CjguiAssociateCommittedCaretOrigin(CJGuiInternalSession *ctx,
    CjguiCandidateCaretProjection *value, CjguiSelectionTransferCapsule *c) {
    // B was not installed during staging. Bind its frozen proposal only here,
    // after the real receipt and the original cell's committed decision exist.
    value.originSnapshot=nil;value.originReceipt=nil;
    CjguiInstalledRangeState *b=c.bInputBasis;
    CjguiInternalSelectionTransferReceipt r=c.candidateReceipt;
    uint32_t state=0;uint8_t cancelled=0;
    if (!c.candidateSceneTransfer || !c.candidateInstallReady || !r.firstResponder ||
        r.transferId!=c.transferId || ctx.installedRangeBasis!=b ||
        value.nodeId!=(int64_t)r.nodeId || ![b.sourceUtf8 isEqualToData:[c.bBody dataUsingEncoding:NSUTF8StringEncoding]] ||
        !CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) ||
        state!=CJGUI_SELECTION_TRANSFER_COMMITTED || cancelled) return;
    int64_t origin[16]={(int64_t)r.transferId,(int64_t)b.candidate.rendererSessionGeneration,
        (int64_t)b.candidate.windowInstanceToken,(int64_t)r.bindingEpoch,(int64_t)r.sceneVersion,
        (int64_t)r.projectionVersion,(int64_t)r.nodeId,r.resourceId,r.nodeKind,
        (int64_t)r.proxyGeneration,(int64_t)r.selectionRevision,b.candidate.ownerVersion,
        c.ownerSelectionRevision,(int64_t)c.bAnchor16,(int64_t)c.bFocus16,1};
    (void)CjguiBindActualCaretOrigin(ctx,value,[NSData dataWithBytes:origin length:sizeof(origin)]);
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_candidate_caret_identity(
    uint64_t session, uint64_t preparationId, uint64_t sceneVersion, uint8_t present,
    int64_t nodeId, int64_t localByte, uint32_t affinity, const uint64_t *semantic, const int64_t *origin16) {
    if (!semantic) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSData *frozen=[NSData dataWithBytes:semantic length:12*sizeof(uint64_t)];
    NSData *origin=origin16 ? [NSData dataWithBytes:origin16 length:16*sizeof(int64_t)] : nil;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInternalRendererStatus result=cjgui_internal_renderer_stage_candidate_caret(session,
            preparationId,sceneVersion,present,nodeId,localByte,affinity);
        if (result!=CJGUI_INTERNAL_RENDERER_OK) return result;
        CjguiCandidateCaretProjection *value=preparationId ? ctx.composablePreparation.caretProjection : ctx.stagedCaretProjection;
        value.semanticIdentity=frozen;
        (void)CjguiBindActualCaretOrigin(ctx,value,origin);
        return result;
    });
}

// Publish only decoration against the current accepted graph. The common
// layer has checked the accepted source-map/body batch. Native checks the real
// installation, unchanged layout and all numeric geometry before any mutation.
static CjguiInternalRendererStatus CjguiAcceptedSelectionPaintRefused(CJGuiInternalSession *ctx,
    uint64_t transfer, const char *reason, uint64_t node) {
    if (getenv("CJGUI_SELECTION_DECORATION_TRACE")) {
        fprintf(stderr, "CJGUI_ACCEPTED_SELECTION_PAINT_REFUSED mono_ns=%llu session=%llu scene=%llu "
            "transfer=%llu reason=%s node=%llu active_projection=%llu\n",
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
            (unsigned long long)ctx.rendererSessionToken, (unsigned long long)ctx.composableSceneVersion,
            (unsigned long long)transfer, reason, (unsigned long long)node,
            (unsigned long long)ctx.composableSceneOverlay.activeProjectionVersion);
    }
    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_accepted_selection_decoration(
    uint64_t session,uint64_t transfer,uint64_t generation,uint64_t binding,
    int64_t ownerVersion,int64_t ownerRevision,int64_t projectionId,uint64_t scene,
    double red,double green,double blue,double alpha,const char *rows,const uint64_t *semantic) {
    if (!rows || !semantic || strlen(rows)>8192 || !projectionId ||
        !CjguiEffectFiniteUnit(red) || !CjguiEffectFiniteUnit(green) ||
        !CjguiEffectFiniteUnit(blue) || !CjguiEffectFiniteUnit(alpha))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSString *wire=[[NSString alloc] initWithUTF8String:rows];
    NSData *key=[NSData dataWithBytes:semantic length:12*sizeof(uint64_t)];
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *b=ctx.installedRangeBasis;
        CjguiCaretInputSnapshot *snapshot=CjguiCaptureCaretInputSnapshot(ctx);
        // Interaction paint can retain the active text node in the new scene.
        // Its real installation and current layout still govern decoration.
        CJGuiInternalComposableSceneNode *target=CjguiCaretPrefixNodeInAcceptedScene(ctx,snapshot,YES);
        if (!target) return CjguiAcceptedSelectionPaintRefused(ctx,transfer,
            snapshot ? "accepted_caret_node" : "caret_snapshot",b.candidate.nodeId);
        if (scene!=ctx.composableSceneVersion || generation!=ctx.sessionGeneration ||
            transfer!=b.selectionTransferId || binding!=b.candidate.bindingEpoch ||
            ownerVersion!=b.candidate.ownerVersion || ownerRevision!=ctx.selectionReceiptOwnerRevision ||
            !CjguiCaretSnapshotMatchesActual(ctx,snapshot))
            return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"actual_selection",b.candidate.nodeId);
        NSArray<NSString *> *records=[wire componentsSeparatedByString:@";"];
        if (!wire.length || records.count>64) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        NSMutableDictionary<NSNumber *,NSArray<NSDictionary *> *> *paint=[NSMutableDictionary dictionary];
        NSColor *color=CjguiComposablePlatformSelectionColor();
        for (NSString *record in records) {
            NSArray<NSString *> *parts=[record componentsSeparatedByString:@":"];
            if (parts.count!=3) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
            uint64_t values[3]={0};
            for (NSUInteger i=0;i<3;i++) {
                const char *begin=parts[i].UTF8String;char *end=NULL;
                if (!begin || *begin<'0' || *begin>'9') return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
                errno=0;values[i]=strtoull(begin,&end,10);
                if (errno || !end || *end || values[i]>INT64_MAX) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
            }
            if (!values[0] || paint[@(values[0])] || values[1]>values[2])
                return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
            CJGuiInternalComposableSceneNode *node=nil;
            for (CJGuiInternalComposableSceneNode *n in ctx.composableNodes)
                if (n.node.nodeId==values[0]) { node=n;break; }
            if (!node || node.node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
                node.index>=ctx.view.composableNodes.count || ctx.view.composableNodes[node.index]!=node ||
                values[2]>node.value.length || !CjguiPositionIsBoundary(node.value,values[1]) ||
                !CjguiPositionIsBoundary(node.value,values[2]))
                return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"row_shape",values[0]);
            NSMutableArray<NSDictionary *> *rects=[NSMutableArray array];
            if (values[2]>values[1]) {
                NSRect visual=CjguiComposableVisualNodeRect(node);
                NSRect textRect=NSOffsetRect(node.preparedTextLayout.textRect,visual.origin.x,visual.origin.y);
                NSRect visible=NSIntersectionRect(textRect,CjguiComposableVisualClipBounds(node));
                if (!NSIsEmptyRect(visible)) {
                    if (![node.preparedTextLayout.storage.string isEqualToString:node.value])
                        return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"layout_body",values[0]);
                    CjguiSelectionPaintGeometry *geometry=CjguiPreparedSelectionPaintGeometry(
                        node.preparedTextLayout,NSMakeRange(values[1],values[2]-values[1]),textRect,visible,YES);
                    if (!geometry || geometry.rects.count>1024) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
                    for (NSValue *rect in geometry.rects) [rects addObject:@{@"rect":rect,@"color":color}];
                }
            }
            paint[@(values[0])]=[rects copy];
        }
        if (!paint[@(target.node.nodeId)])
            return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"target_row",target.node.nodeId);
        for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes)
            if (node.textDeclaredSelectionDecorations.count && !paint[@(node.node.nodeId)])
                return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"old_decoration",node.node.nodeId);
        const uint64_t *k=key.bytes;
        NSUInteger anchor=k[10]>k[11] ? b.actualSelectionEnd16 : b.actualSelectionStart16;
        NSUInteger focus=k[10]>k[11] ? b.actualSelectionStart16 : b.actualSelectionEnd16;
        NSString *body=[[NSString alloc] initWithData:snapshot.body encoding:NSUTF8StringEncoding];
        if (focus>body.length) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        CjguiCandidateCaretProjection *caret=[CjguiCandidateCaretProjection new];
        caret.present=YES;caret.usesByteOffset=YES;caret.nodeId=target.node.nodeId;caret.affinity=2;
        caret.localByte=[[body substringToIndex:focus] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        caret.semanticIdentity=key;
        int64_t origin[16]={(int64_t)transfer,(int64_t)generation,(int64_t)b.candidate.windowInstanceToken,
            (int64_t)binding,(int64_t)b.candidate.installedSceneVersion,(int64_t)b.installedProjectionVersion,
            (int64_t)b.candidate.nodeId,b.candidate.resourceId,b.proxyNodeKind,(int64_t)b.proxyGeneration,
            (int64_t)b.selectionRevision,ownerVersion,ownerRevision,(int64_t)anchor,(int64_t)focus,1};
        NSRect caretRect=NSZeroRect;
        if (!CjguiBindActualCaretOrigin(ctx,caret,[NSData dataWithBytes:origin length:sizeof(origin)]))
            return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"caret_origin",target.node.nodeId);
        if (CjguiCandidateCaretRect(target,caret.localByte,caret.affinity,&caretRect)!=0)
            return CjguiAcceptedSelectionPaintRefused(ctx,transfer,"caret_rect",target.node.nodeId);
        caret.rect=caretRect;
        // The entire numeric batch is now admitted. No layout, glyph tiles,
        // input graph, candidate scene or installation has been created.
        for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
            NSArray *rects=paint[@(node.node.nodeId)];
            if (rects) node.textDeclaredSelectionDecorations=rects;
            if (node.textCaretIsDeclared) { node.textCaretIsDeclared=NO;node.textCaretRect=NSZeroRect; }
        }
        NSRect targetRect=CjguiComposableVisualNodeRect(target);
        target.textCaretRect=NSOffsetRect(caret.rect,targetRect.origin.x,targetRect.origin.y);
        target.textCaretIsDeclared=!NSIsEmptyRect(target.textCaretRect);
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        NSData *previousKey=ctx.acceptedCaretProjection.semanticIdentity;
        const uint64_t *previous=previousKey.length==key.length ? previousKey.bytes : NULL;
        if (overlay.pointerCaptureActive &&
            overlay.pointerCaptureNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            k[10]!=k[11] && (!previous || previous[10]!=k[10] || previous[11]!=k[11])) {
            caret.acceptedDragPaintGesture=overlay.pointerCaptureGestureEpoch;
            caret.acceptedDragPaintScene=scene;
        }
        ctx.acceptedCaretProjection=caret;
        overlay.hasDeclaredInputCaret=YES;overlay.declaredInputCaretNodeId=caret.nodeId;
        overlay.declaredInputCaretRect=caret.rect;
        ctx.selectionPaintTransferId=0;ctx.selectionPaintStagedScene=0;
        if (getenv("CJGUI_CARET_FINISH_TRACE"))
            fprintf(stderr,"CJGUI_ACCEPTED_SELECTION_PAINT mono_ns=%llu session=%llu phase=staged transfer=%llu scene=%llu owner_version=%lld owner_revision=%lld projection_id=%lld node=%llu source_anchor=%llu source_focus=%llu reused_layout=1\n",
                (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),(unsigned long long)session,
                (unsigned long long)transfer,(unsigned long long)scene,(long long)ownerVersion,
                (long long)ownerRevision,(long long)projectionId,(unsigned long long)target.node.nodeId,
                (unsigned long long)k[10],(unsigned long long)k[11]);
        CjguiPublishAcceptedCaretValue(ctx);
        [overlay resetCaretBlink];[overlay setNeedsDisplay:YES];[ctx.view setNeedsDisplay:YES];
        // AppKit invalidation does not submit the Metal selection decoration.
        // Reuse the coalesced accepted-scene request after this legal commit;
        // caret visibility changes must not be the only route to a frame.
        [overlay scheduleAcceptedScenePresent];
        // Start the existing accepted-scene acquisition before the display
        // tick. The tick still encodes the latest accepted paint, once, and
        // an in-flight or prepared consumer keeps its existing drawable.
        NSWindow *window=overlay.window;
        if (k[10]!=k[11] && overlay.acceptedScenePresentScheduled && window.isKeyWindow &&
            (window.occlusionState & NSWindowOcclusionStateVisible) &&
            !ctx.composablePreparation && !ctx.composableScenePublishInProgress &&
            ctx.view.drawableAcquireSlot.state==0) {
            (void)CjguiRequestDrawableLease(ctx,0,0);
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
