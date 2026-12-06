CjguiInternalRendererStatus cjgui_internal_renderer_window_state(uint64_t session,uint64_t *words) {
    if(!words)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(words, 0, CjguiSystemWindowSnapshotWordCount * sizeof(uint64_t));
    if(!session || session>kCjguiSessionCapacity)return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if(CjguiIsMainThread())CjguiPublishViewportSnapshot(CjguiLookupSession(session));
    return CjguiCopySystemWindowSnapshot((NSUInteger)(session - 1), words);
}
CjguiInternalRendererStatus cjgui_internal_renderer_request_full_screen(uint64_t session,uint32_t enabled) {
    if(enabled>1)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(!ctx.window || ctx.destroyed || ctx.closeRequested || ctx.window.isMiniaturized)
            return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        BOOL desired=enabled!=0,actual=(ctx.window.styleMask&NSWindowStyleMaskFullScreen)!=0;
        if(ctx.fullScreenTransition || ctx.fullScreenRequestPending)
            return (ctx.fullScreenRequestPending && ctx.desiredFullScreen==desired) ?
                CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(actual==desired)return CJGUI_INTERNAL_RENDERER_OK;
        ctx.fullScreenRequestPending=YES;ctx.desiredFullScreen=desired;ctx.fullScreenLastFailure=0;
        [ctx.window toggleFullScreen:nil];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus
cjgui_internal_renderer_probe_image_texture(uint64_t session, uint64_t nodeId,
                                            int32_t *outFound, int32_t *outHasTexture,
                                            int32_t *outCacheKeyLength, int32_t *outFailed) {
    if (!outFound || !outHasTexture || !outCacheKeyLength || !outFailed) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outFound = 0;
    *outHasTexture = 0;
    *outCacheKeyLength = 0;
    *outFailed = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId) continue;
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) continue;
        *outFound = 1;
        *outHasTexture = node.imageTexture ? 1 : 0;
        *outCacheKeyLength = (int32_t)node.imageTextureCacheKey.length;
        *outFailed = (node.imageTexture == nil && node.imageTextureCacheKey.length == 0) ? 1 : 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

static CjguiInternalRendererStatus
CjguiDeclareInputCaretOnOverlay(CJGuiInternalComposableSceneOverlay *overlay, int64_t nodeId,
                                double x, double y, double width, double height) {
    if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (nodeId < 0) {
        [overlay withdrawDeclaredInputCaret];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    NSRect rect = NSMakeRect(x, y, width, height);
    BOOL changed = !overlay.hasDeclaredInputCaret || overlay.declaredInputCaretNodeId != nodeId ||
        !NSEqualRects(overlay.declaredInputCaretRect, rect);
    overlay.declaredInputCaretNodeId = nodeId;
    overlay.declaredInputCaretRect = rect;
    overlay.hasDeclaredInputCaret = YES;
    BOOL attached = NO;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId != (uint64_t)nodeId) continue;
        NSRect previousRect = node.textCaretRect;
        BOOL previousDeclared = node.textCaretIsDeclared;
        [overlay applyDeclaredInputCaretToNode:node];
        attached = node.textCaretIsDeclared &&
            (!previousDeclared || !NSEqualRects(previousRect, node.textCaretRect));
        break;
    }
    if (changed) [overlay resetCaretBlink];
    else [overlay scheduleCaretBlink];
    if (attached) {
        [overlay applyCaretBlinkPaintState];
        [overlay setNeedsDisplay:YES];
        [overlay scheduleAcceptedScenePresent];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_declare_input_caret(uint64_t session, int64_t nodeId,
                                            double x, double y, double width, double height) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus result;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result=cjgui_internal_renderer_declare_input_caret(session,nodeId,x,y,width,height);
        });
        return result;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiInvalidateAcceptedCaretValue(session); // legacy pixels are not semantic proof
    if (getenv("PHAROS_TRACE_RUNS")) fprintf(stderr, "PHAROS_CARET_DECLARE node=%lld x=%.1f y=%.1f w=%.1f h=%.1f\n", (long long)nodeId, x, y, width, height);
    return CjguiDeclareInputCaretOnOverlay(ctx.composableSceneOverlay, nodeId, x, y, width, height);
}

static CjguiInternalRendererStatus
CjguiWindowActivationStateOnMain(uint64_t session, int32_t *outKey,
                                 int32_t *outMain, int32_t *outAppActive) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view || !ctx.window ||
        ctx.view.window != ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSWindow *window = ctx.window;
    *outKey = window.isKeyWindow ? 1 : 0;
    *outMain = window.isMainWindow ? 1 : 0;
    *outAppActive = NSApp.isActive ? 1 : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_window_activation_state(uint64_t session, int32_t *outKey,
                                                int32_t *outMain, int32_t *outAppActive) {
    if (!outKey || !outMain || !outAppActive) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiWindowActivationStateOnMain(session, outKey, outMain, outAppActive);
        });
        return status;
    }
    return CjguiWindowActivationStateOnMain(session, outKey, outMain, outAppActive);
}

// Bring this window to the front and make it key. Needed by any caller that wants
// to drive real pointer/scroll input at the window without depending on an
// external automation tool's focus step.
static CjguiInternalRendererStatus CjguiActivateWindowOnMain(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view || !ctx.window ||
        ctx.view.window != ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    [ctx.window orderFrontRegardless];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_activate_window(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiActivateWindowOnMain(session);
        });
        return status;
    }
    return CjguiActivateWindowOnMain(session);
}

// The window's on-screen frame, in TOP-LEFT origin coordinates. A caller needs
// this to place a synthetic pointer or a native overlay at a scene point without
// guessing the window's position.
CjguiInternalRendererStatus
cjgui_internal_renderer_window_frame(uint64_t session, int64_t *outX, int64_t *outY,
                                     int64_t *outWidth, int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.view.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSRect frame = ctx.view.window.frame;
    NSScreen *screen = ctx.view.window.screen ?: [NSScreen mainScreen];
    CGFloat screenHeight = screen ? NSMaxY(screen.frame) : 0.0;
    *outX = (int64_t)llround(NSMinX(frame));
    *outY = (int64_t)llround(screenHeight - NSMaxY(frame));
    *outWidth = (int64_t)llround(NSWidth(frame));
    *outHeight = (int64_t)llround(NSHeight(frame));
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint32_t cjgui_internal_renderer_selection_background_version(void) {
    return 2;
}

#ifdef CJGUI_INTERNAL_TESTING
#define CJGUI_INTERNAL_TEXT_RUN_BATCH_TESTING 1
static uint64_t gCjguiTextRunBatchNodeVisits;
#endif

// Run transport, COW and glyph invalidation have one main-thread writer.
// The optional slot list belongs only to this synchronous batch; no scene
// index/cache or borrowed pointer survives the call.
static CjguiInternalRendererStatus CjguiApplyComposableTextRunsOnMain(CJGuiInternalSession *ctx,
    uint64_t nodeId, NSString *runString, NSArray<NSNumber *> *slots) {
    if (!ctx.composableTextStyleRunsRaw) {
        ctx.composableTextStyleRunsRaw = [NSMutableDictionary dictionary];
    }
    NSString *previousRuns = ctx.composableTextStyleRunsRaw[@(nodeId)];
    BOOL runsChanged = ![previousRuns isEqualToString:runString];
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    BOOL glyphRunsChanged = runsChanged;
    if (overlay.activeNodeId == nodeId &&
        overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
        // Tagged selection backgrounds are the existing scene decoration
        // path. Keep their complete declaration, but do not claim a change
        // to the accepted TextKit glyph source during private preparation.
        glyphRunsChanged = ![CjguiComposableRasterStyleSignature(previousRuns ?: @"")
            isEqualToString:CjguiComposableRasterStyleSignature(runString)];
    }
    ctx.composableTextStyleRunsRaw[@(nodeId)] = runString;
    // The transport table names B after configure, while the accepted A
    // proxy remains the input source until successful publication. Stamping
    // A or advancing its attributed generation here would retire B's own
    // frozen source merely because B transported its declarations.
    BOOL candidateStaging=ctx.stagedComposableSceneVersion &&
        ctx.stagedComposableSceneVersion!=ctx.composableSceneVersion;
    NSUInteger count = slots ? slots.count : ctx.stagedComposableNodes.count;
    for (NSUInteger ordinal=0; ordinal<count; ++ordinal) {
        NSUInteger index = slots ? slots[ordinal].unsignedIntegerValue : ordinal;
#ifdef CJGUI_INTERNAL_TESTING
        if (slots) gCjguiTextRunBatchNodeVisits++;
#endif
        CJGuiInternalComposableSceneNode *staged=ctx.stagedComposableNodes[index];
        if (staged.node.nodeId!=nodeId) continue;
        // Complete scene declarations repeat even empty runs. Compare against
        // this node's accepted signature, not only the transport table: that
        // table can already name a discarded candidate. Identical declarations
        // do not change the node and must not defeat sparse scene COW reuse.
        if ([(staged.styleRunsSignature ?: @"") isEqualToString:runString]) continue;
        if (candidateStaging && [ctx.composableNodes containsObject:staged]) {
            staged=CjguiCloneComposableSceneNode(ctx,staged,(uint32_t)index,ctx.stagedComposableSceneVersion);
            if (!staged) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[index]=staged;
        }
        staged.styleRunsSignature=runString;
    }
    if (!candidateStaging) {
        for (CJGuiInternalComposableSceneNode *accepted in ctx.composableSceneOverlay.nodes) {
            if (accepted.node.nodeId == nodeId) accepted.styleRunsSignature = runString;
        }
    }
    // A run update for the focused node must invalidate the active multiline
    // texture too: bump the attributed generation the same way a composition
    // event does, so the refresh key changes and the runs are re-derived into
    // the storage on the next prepare.
    // Scene publication repeats declarations, including empty runs. Only a
    // different value changes glyph provenance; unchanged publication still
    // stamps candidate nodes without invalidating their retained body tiles.
    if (!candidateStaging && glyphRunsChanged && overlay && nodeId != 0 && overlay.activeNodeId == nodeId) {
        overlay.activeTextAttributedGeneration += 1;
    }
    // Env-gated so a production run stays quiet; the same probe is what located
    // the two open defects below.
    if (getenv("PHAROS_TRACE_RUNS")) {
        fprintf(stderr, "PHAROS_RUNS_SET node=%llu value=%s\n", (unsigned long long)nodeId,
                runString.UTF8String);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}


static CjguiInternalRendererStatus CjguiSetComposableTextRunsOnMain(uint64_t session,
    uint64_t nodeId, const char *encoded) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSString *value = nil;
    CjguiInternalRendererStatus status = CjguiDecodeComposableTextRuns(encoded, &value);
    return status == CJGUI_INTERNAL_RENDERER_OK
        ? CjguiApplyComposableTextRunsOnMain(ctx, nodeId, value, nil) : status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_text_runs(uint64_t session, uint64_t nodeId, const char *encoded) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, 0, 108u, ^{
            status = CjguiSetComposableTextRunsOnMain(session, nodeId, encoded);
        });
        return status;
    }
    return CjguiSetComposableTextRunsOnMain(session, nodeId, encoded);
}

static CjguiInternalRendererStatus CjguiSetComposableTextRunsBatchOnMain(uint64_t session,
    uint64_t projectionVersion, uint32_t count, const uint64_t *nodeIds, const char *const *encoded) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!count || count > 1024 || !nodeIds || !encoded) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!projectionVersion || ctx.stagedComposableSceneVersion != projectionVersion)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiTextRunBatchNodeVisits = 0;
#endif
    // Validate the complete borrowed declaration before mutating its first
    // slot. Empty clears are values too, and use the one immutable empty string.
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:count];
    for (uint32_t i=0; i<count; ++i) {
        NSString *value = nil;
        CjguiInternalRendererStatus status = CjguiDecodeComposableTextRuns(encoded[i], &value);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        [values addObject:value];
    }
    NSMutableDictionary<NSNumber *, NSMutableArray<NSNumber *> *> *indices = [NSMutableDictionary dictionary];
    for (NSUInteger i=0; i<ctx.stagedComposableNodes.count; ++i) {
        NSNumber *key = @(ctx.stagedComposableNodes[i].node.nodeId);
        NSMutableArray<NSNumber *> *slots = indices[key];
        if (!slots) { slots = [NSMutableArray array]; indices[key] = slots; }
        [slots addObject:@(i)];
#ifdef CJGUI_INTERNAL_TESTING
        gCjguiTextRunBatchNodeVisits++;
#endif
    }
    for (uint32_t i=0; i<count; ++i) {
        CjguiInternalRendererStatus status = CjguiApplyComposableTextRunsOnMain(ctx,
            nodeIds[i], values[i], indices[@(nodeIds[i])] ?: @[]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_text_runs_batch(uint64_t session,
    uint64_t projectionVersion, uint32_t count, const uint64_t *nodeIds, const char *const *encoded) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, 0, 108u, ^{
            status = CjguiSetComposableTextRunsBatchOnMain(session, projectionVersion, count, nodeIds, encoded);
        });
        return status;
    }
    return CjguiSetComposableTextRunsBatchOnMain(session, projectionVersion, count, nodeIds, encoded);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text(uint64_t session, const char *text,
                                                double fontSize, uint32_t fontWeight,
                                                uint32_t fontFamily, uint32_t maximumWidth,
                                                CjguiInternalRendererTextMeasurement *outMeasurement) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE, ^{
            status = CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily, maximumWidth, outMeasurement, 0.0, 0.0);
        });
        return status;
    }
    return CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily, maximumWidth, outMeasurement, 0.0, 0.0);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text_typography(uint64_t session, const char *text,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t maximumWidth,
    double letterSpacing, double lineHeightPoints, CjguiInternalRendererTextMeasurement *outMeasurement) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE, ^{
            status = CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily,
                maximumWidth, outMeasurement, letterSpacing, lineHeightPoints);
        });
        return status;
    }
    return CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily,
        maximumWidth, outMeasurement, letterSpacing, lineHeightPoints);
}

// Frozen attributed input is shared by synchronous/async scalar measurement
// and the existing painter's TextKit builder. No view or live owner is read by
// the worker, and no default line-height multiplication estimates mixed lines.
static CjguiInternalRendererStatus CjguiFreezeStyledMeasurement(const char *text,
    double fontSize,uint32_t weight,uint32_t family,uint32_t width,double spacing,double lineHeight,
    uint32_t limit,uint32_t overflow,const char *runs,CJGuiInternalComposableSceneNode **outNode,
    NSAttributedString **outText,NSFont **outFont) {
    if (!text || !isfinite(fontSize) || fontSize<=0 || fontSize>144 || weight>1000 ||
        limit>1000000 || overflow>1 || !isfinite(spacing) || !isfinite(lineHeight))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!CjguiComposableTextWithinLayoutBudget(text) || (runs && strnlen(runs,65537)>65536))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *value=[[NSString alloc] initWithUTF8String:text];
    NSString *encoded=runs ? [[NSString alloc] initWithUTF8String:runs] : @"";
    if (!value || !encoded) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    CJGuiInternalComposableSceneNode *node=[CJGuiInternalComposableSceneNode new];
    node.node=(CjguiInternalRendererComposableNode){.nodeKind=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT,
        .width=width?(int64_t)width+14:UINT32_MAX,.height=1ll<<40,.fontSize=fontSize,.fontWeight=weight,
        .fontFamily=family,.letterSpacing=spacing,.lineHeightPoints=lineHeight,.textAlpha=1,
        .textMaxLines=limit,.textOverflow=overflow};
    node.value=value;node.styleRunsSignature=encoded;
    if (!CjguiComposableFont(node)) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    NSData *decoded = nil;
    if (encoded.length) {
        CjguiInternalRendererStatus status = CjguiComposableValidateSelectionBackgroundRuns(encoded, value);
        if (status) return status;
        decoded = CjguiComposableDecodeStyleRuns(encoded);
    }
    NSUInteger byteLength=strlen(text),count=decoded.length/sizeof(CjguiInternalTextStyleRun);
    if (encoded.length && !count) return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    const CjguiInternalTextStyleRun *items=decoded.bytes;
    for(NSUInteger i=0;i<count;i++) {
        CjguiInternalTextStyleRun run=items[i];
        if (run.start>=run.end || run.end>byteLength ||
            !CjguiStrictUtf8Boundary(text,byteLength,run.start) || !CjguiStrictUtf8Boundary(text,byteLength,run.end))
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
        if (run.selectionBackground) continue;
        if (!isfinite(run.fontSize) || run.fontSize<0 || run.fontSize>144 || run.fontWeight>1000)
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
        float components[]={run.red,run.green,run.blue,run.alpha,run.backgroundRed,run.backgroundGreen,run.backgroundBlue,run.backgroundAlpha};
        for(NSUInteger c=0;c<8;c++)if(!isfinite(components[c]) || components[c]<0 || components[c]>1)
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    }
    NSFont *font=nil;
    NSAttributedString *frozen=CjguiFreezeTextAttributes(node,value,decoded,&font);
    if (!frozen || !font) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNode=node;*outText=frozen;*outFont=font;
    return CJGUI_INTERNAL_RENDERER_OK;
}
static BOOL CjguiMeasureFrozenStyledText(CJGuiInternalComposableSceneNode *node,
    NSAttributedString *frozen,NSFont *font,CjguiInternalRendererTextMeasurement *output) {
    CjguiPreparedTextNodeLayout *p=CjguiBuildPreparedAttributedLayout(node,frozen,font,nil,0);
    if (!p) return NO;
    [p.layoutManager ensureLayoutForTextContainer:p.container];
    NSRect used=[p.layoutManager usedRectForTextContainer:p.container];
    CGFloat height=NSMaxY(used),line=p.defaultLineHeight,baseline=font.ascender;
    if (p.layoutManager.numberOfGlyphs) {
        NSRect first=[p.layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
        line=first.size.height;baseline=first.origin.y+[p.layoutManager locationForGlyphAtIndex:0].y;
    }
    if (p.layoutManager.extraLineFragmentTextContainer==p.container &&
        (!p.container.maximumNumberOfLines || NSMaxY(p.layoutManager.extraLineFragmentRect)<=height+line))
        height=MAX(height,NSMaxY(p.layoutManager.extraLineFragmentRect));
    if (frozen.length==0) height=line;
    if (!isfinite(height) || !isfinite(used.size.width) || height>UINT32_MAX) return NO;
    *output=(CjguiInternalRendererTextMeasurement){.width=(uint32_t)ceil(MAX(0,used.size.width)),
        .height=(uint32_t)ceil(MAX(1,height)),.lineHeight=(uint32_t)ceil(MAX(1,line)),
        .baseline=(uint32_t)ceil(MAX(0,baseline))};
    return YES;
}
CjguiInternalRendererStatus cjgui_internal_renderer_measure_composable_styled_text(
    uint64_t session,const char *text,double fontSize,uint32_t weight,uint32_t family,uint32_t width,
    double spacing,double lineHeight,uint32_t limit,uint32_t overflow,const char *runs,
    CjguiInternalRendererTextMeasurement *output) {
    if (!output) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(output,0,sizeof(*output));
    __block CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    void (^work)(void)=^{ @autoreleasepool {
        CJGuiInternalSession *ctx=CjguiLookupSession(session);
        if (!ctx || !ctx.view || ctx.destroyed) {status=CJGUI_INTERNAL_RENDERER_INVALID_SESSION;return;}
#ifdef CJGUI_INTERNAL_TESTING
        if(ctx.forcedComposableMeasurementFailures){ctx.forcedComposableMeasurementFailures--;status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;return;}
#endif
        CJGuiInternalComposableSceneNode *node=nil;NSAttributedString *frozen=nil;NSFont *font=nil;
        status=CjguiFreezeStyledMeasurement(text,fontSize,weight,family,width,spacing,lineHeight,limit,overflow,
            runs,&node,&frozen,&font);
        if (!status) {
            if(ctx.composableTextMeasurementCount<UINT32_MAX)ctx.composableTextMeasurementCount++;
            if (!CjguiMeasureFrozenStyledText(node,frozen,font,output))status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }};
    if (CjguiIsMainThread()) work();
    else if (gCjguiMainThreadDispatchEnabled) CjguiOwnerTraceDispatchSync(session,0,CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE,work);
    return status;
}
int32_t cjgui_async_composable_styled_text_begin(const char *text,uint64_t byteLength,double fontSize,
    uint32_t weight,uint32_t family,uint32_t width,double spacing,double lineHeight,uint32_t limit,
    uint32_t overflow,const char *runs,uint64_t *outHandle) {
    if (!outHandle) return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    *outHandle=0;
    size_t runBytes = runs ? strnlen(runs, 65537) : 0;
    if (!text || byteLength>131072 || strnlen(text,(size_t)byteLength+1)!=byteLength || runBytes > 65536)
        return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    __block CJGuiInternalComposableSceneNode *node=nil;
    __block NSAttributedString *frozen=nil;__block NSFont *font=nil;
    __block CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    void (^snapshot)(void)=^{@autoreleasepool{
        status=CjguiFreezeStyledMeasurement(text,fontSize,weight,family,width,spacing,lineHeight,limit,overflow,
            runs,&node,&frozen,&font);
    }};
    if (CjguiIsMainThread()) snapshot();else dispatch_sync(dispatch_get_main_queue(),snapshot);
    if (status) return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    int result=CjguiAsyncTextMetricsBeginPrepared((const uint8_t *)text,(size_t)byteLength,font,width,
        (size_t)byteLength+runBytes,^(CjguiAsyncTextMetrics *metrics){
            CjguiInternalRendererTextMeasurement value={0};
            BOOL ok=CjguiMeasureFrozenStyledText(node,frozen,font,&value);
            if(ok)*metrics=(CjguiAsyncTextMetrics){value.width,value.height,value.lineHeight,value.baseline};
            return (int)ok;
        },outHandle);
    if(result==CJGUI_ASYNC_MEASURE_STARTED && !CjguiAsyncMeasureRetainFontLease(*outHandle,node)) {
        CjguiAsyncMultilineMeasureRelease(*outHandle,CJGUI_ASYNC_MEASURE_RELEASE_ABANDONED);
        *outHandle=0;return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    }
    return result;
}

static CjguiInternalRendererStatus CjguiMeasureComposableMultilineNaturalHeightOnMain(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight, double letterSpacing, double lineHeightPoints) {
    if (!outHeight || contentWidth == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outHeight = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.forcedComposableMeasurementFailures > 0) {
        ctx.forcedComposableMeasurementFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!CjguiComposableTextWithinLayoutBudget(text))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (ctx.composableTextMeasurementCount < UINT32_MAX) ctx.composableTextMeasurementCount += 1;
    NSFont *font = CjguiComposableFontForStyle(fontSize, fontWeight, fontFamily);
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!font || !value) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSMutableDictionary *attributes = [@{NSFontAttributeName: font, NSParagraphStyleAttributeName: paragraph} mutableCopy];
    CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:value attributes:attributes];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc]
        initWithSize:NSMakeSize((CGFloat)contentWidth, CGFLOAT_MAX / 4.0)];
    container.widthTracksTextView = NO;
    container.lineFragmentPadding = 0.0;
    [layoutManager addTextContainer:container];
    // usedRect alone can describe only the portion TextKit has already laid
    // out. Complete this independent stack before reading any geometry.
    [layoutManager ensureLayoutForTextContainer:container];
    if (value.length > 0 && layoutManager.firstUnlaidCharacterIndex < value.length) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CGFloat lineHeight = CjguiComposableLineHeight(lineHeightPoints);
    if (lineHeight == 0.0) lineHeight = MAX(1.0, font.ascender - font.descender + font.leading);
    NSRect used = [layoutManager usedRectForTextContainer:container];
    CGFloat height = MAX(lineHeight, NSMaxY(used));
    if (layoutManager.extraLineFragmentTextContainer == container &&
        !NSIsEmptyRect(layoutManager.extraLineFragmentRect)) {
        height = MAX(height, NSMaxY(layoutManager.extraLineFragmentRect));
    }
    if (!isfinite(height) || height < 0.0 || height > UINT32_MAX) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outHeight = (uint32_t)ceil(height);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE, ^{
            status = CjguiMeasureComposableMultilineNaturalHeightOnMain(
                session, text, fontSize, fontWeight, fontFamily, contentWidth, outHeight, 0.0, 0.0);
        });
        return status;
    }
    return CjguiMeasureComposableMultilineNaturalHeightOnMain(
        session, text, fontSize, fontWeight, fontFamily, contentWidth, outHeight, 0.0, 0.0);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height_typography(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, double letterSpacing, double lineHeightPoints, uint32_t *outHeight) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE, ^{
            status = CjguiMeasureComposableMultilineNaturalHeightOnMain(session, text, fontSize, fontWeight,
                fontFamily, contentWidth, outHeight, letterSpacing, lineHeightPoints);
        });
        return status;
    }
    return CjguiMeasureComposableMultilineNaturalHeightOnMain(session, text, fontSize, fontWeight,
        fontFamily, contentWidth, outHeight, letterSpacing, lineHeightPoints);
}
