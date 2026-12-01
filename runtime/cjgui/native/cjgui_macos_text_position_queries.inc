// Read-only accepted text geometry, caret and viewport position queries.

static CjguiInternalRendererStatus CjguiTextPositionImpl(
    uint64_t session, uint64_t nodeId, uint64_t expectedSceneVersion, uint32_t op,
    int64_t displayByte, uint32_t side, uint64_t lease, uint64_t id, uint32_t direction,
    double x, double y, uint64_t *meta, double *rect) {
    if (!meta || !rect) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(meta,0,8*sizeof(uint64_t)); memset(rect,0,4*sizeof(double));
    CJGuiInternalSession *ctx=CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (expectedSceneVersion && expectedSceneVersion!=ctx.composableSceneVersion) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (op>3 || direction>1 || !isfinite(x) || !isfinite(y)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CJGuiInternalComposableSceneNode *node=nil;
    for (CJGuiInternalComposableSceneNode *n in ctx.composableSceneOverlay.nodes) if (n.node.nodeId==nodeId) { node=n; break; }
    if (!node) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    // Queries read accepted display bytes. Unaccepted proxy edits must not
    // create a fresh layout and silently change the meaning of an old ticket.
    NSString *text=CjguiComposableGpuTextValue(node);
    // Single-line controls paint their label before the value, but the text
    // session owns only value bytes. Keep the accepted full TextKit layout and
    // map its insertion stops at this boundary; a Chinese label must never turn
    // one Right into three owner bytes or expose its label to editing.
    BOOL labelledInput=(node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) && node.label.length>0;
    NSUInteger valueStart=labelledInput ? node.label.length+1 : 0;
    NSString *positionText=labelledInput ? (node.value ?: @"") : text;
    CjguiPreparedTextNodeLayout *p=node.preparedTextLayout;
    if (!p || ![p.storage.string isEqualToString:text]) {
        if (id) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *runs=CjguiComposableDecodeStyleRuns(node.styleRunsSignature ?: ctx.composableTextStyleRunsRaw[@(nodeId)]);
        p=CjguiPrepareTextNodeLayout(node,text,1.0,runs,ctx);
        if (!p) return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
        node.preparedTextLayout=p;
    }
    ctx.positionQueryCount = CjguiSaturatingAddU64(ctx.positionQueryCount, 1);
    NSUInteger length=[positionText lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    const char *utf8=positionText.UTF8String;
    if (op!=1 && (displayByte<0 || (uint64_t)displayByte>length ||
        !CjguiStrictUtf8Boundary(utf8,length,(NSUInteger)displayByte))) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSRect visual=CjguiComposableVisualNodeRect(node);
    double localX=x-visual.origin.x-p.textRect.origin.x, localY=y-visual.origin.y-p.textRect.origin.y;
    // Discriminating record for "a drag on a visual fragment selects nothing":
    // the product passes view coordinates and the native side subtracts the node
    // origin, so print every term of that subtraction plus the resolved ordinal.
    // Without the terms a hit that lands on the fragment's END looks identical
    // to a hit that legitimately belongs there.
    if (getenv("CJGUI_TEXT_POINT_TRACE") != NULL && op==1) {
        static uint32_t pointTraceCount = 0;
        if (pointTraceCount < 256) {
            pointTraceCount += 1;
            fprintf(stderr, "CJGUI_TEXT_POINT node=%llu in=%.2f,%.2f visual_origin=%.2f,%.2f "
                "textRect=%.2f,%.2f,%.2f,%.2f local=%.2f,%.2f nodeRect=%.2f,%.2f,%.2f,%.2f\n",
                (unsigned long long)nodeId, x, y, visual.origin.x, visual.origin.y,
                p.textRect.origin.x, p.textRect.origin.y, p.textRect.size.width, p.textRect.size.height,
                localX, localY, node.node.x, node.node.y, node.node.width, node.node.height);
        }
    }
    NSUInteger character=op==1 ? 0 : valueStart+CjguiComposableUtf16OffsetForByte(utf8,length,(NSUInteger)displayByte);
    if (!CjguiPositionIsBoundary(text,character)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiPositionLine *line=nil; NSUInteger ordinal=0;
    CjguiInternalRendererStatus st;
    if (op==1) {
        NSUInteger glyphs=p.layoutManager.numberOfGlyphs;
        // A point BELOW the laid-out text must resolve to the END of the text.
        // glyphIndexForPoint: returns glyph 0 for such a point (not the last
        // glyph), so an unguarded hit mapped it through the FIRST line: a drag
        // whose start and end were both outside a short line then collapsed to
        // the same offset and selected nothing. Zed/GPUI clamp an out-of-range
        // hit to the nearest line, and below the last line to the text end.
        NSRect used = [p.layoutManager usedRectForTextContainer:p.container];
        // usedRectForTextContainer: is empty until the layout is materialised,
        // so fall back to the node's own text rect rather than silently losing
        // the clamp on an early query.
        NSRect extent = !NSIsEmptyRect(used) ? used : p.textRect;
        BOOL belowText = glyphs > 0 && !NSIsEmptyRect(extent) && localY > NSMaxY(extent);
        BOOL extra=glyphs==0 || belowText ||
            (!NSIsEmptyRect(p.layoutManager.extraLineFragmentRect) && localY>=p.layoutManager.extraLineFragmentRect.origin.y);
        NSUInteger glyph=extra ? 0 : MIN([p.layoutManager glyphIndexForPoint:NSMakePoint(localX,localY) inTextContainer:p.container],glyphs-1);
        st=CjguiPositionLineForGlyph(p,glyph,extra,&line);
        if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
        ordinal=CjguiPositionNearest(line,localX);
        if (getenv("CJGUI_TEXT_POINT_TRACE") != NULL) {
            static uint32_t pointResolveCount = 0;
            if (pointResolveCount < 256) {
                pointResolveCount += 1;
                fprintf(stderr, "CJGUI_TEXT_POINT_RESOLVE node=%llu glyphs=%lu below_text=%u extra=%u glyph=%lu "
                    "ordinal=%lu used=%.2f,%.2f,%.2f,%.2f local=%.2f,%.2f\n",
                    (unsigned long long)nodeId, (unsigned long)glyphs, (unsigned)belowText, (unsigned)extra,
                    (unsigned long)glyph, (unsigned long)ordinal,
                    used.origin.x, used.origin.y, used.size.width, used.size.height, localX, localY);
            }
        }
    } else {
        st=CjguiPositionResolve(p,character,side,lease,id,&line,&ordinal);
        if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
    }
    BOOL boundary=NO;
    if (op==3) {
        CjguiPositionLine *adjacent=nil;
        st=CjguiPositionAdjacentLine(p,line,direction!=0,&adjacent,&boundary);
        if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
        if (!boundary) { line=adjacent; ordinal=CjguiPositionNearest(line,localX); }
    } else if (op==2) {
        const CjguiPositionStop *s=line.stops.bytes;
        CjguiPositionStop current=s[ordinal];
        // Display-order movement within the current platform branch. The
        // keyboard edge across a soft wrap skips its equal-character rendering
        // alias once, as NSTextView moveLeft:/moveRight: does. Both stop records
        // remain available to hit/caret and vertical navigation.
        NSUInteger next=CjguiPositionStepWithinLine(line,ordinal,direction!=0);
        if (next!=NSNotFound) {
            ordinal=next;
        } else {
            CjguiPositionLine *adjacent=nil;
            st=CjguiPositionAdjacentLine(p,line,direction!=0,&adjacent,&boundary);
            if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
            if (!boundary) {
                line=adjacent;
                const CjguiPositionStop *e=line.stops.bytes;
                NSUInteger count=line.stops.length/sizeof(*e);
                ordinal=0;
                for (NSUInteger i=1;i<count;i++) if (direction ? e[i].x<e[ordinal].x : e[i].x>e[ordinal].x) ordinal=i;
                if (!line.extra && e[ordinal].character==current.character) {
                    NSUInteger keyboardEdge=CjguiPositionStepWithinLine(line,ordinal,direction!=0);
                    if (keyboardEdge!=NSNotFound) ordinal=keyboardEdge;
                }
            }
        }
    }
    const CjguiPositionStop *s=line.stops.bytes; CjguiPositionStop stop=s[ordinal];
    if (labelledInput && stop.character<valueStart) {
        st=CjguiPositionResolve(p,valueStart,2,0,0,&line,&ordinal);
        if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
        s=line.stops.bytes;stop=s[ordinal];
        if (op==2) boundary=YES;
    }
    if (stop.character<valueStart) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSUInteger valueCharacter=stop.character-valueStart;
    NSUInteger byte=CjguiByteOffsetForUtf16Index(positionText,utf8,length,valueCharacter);
    if (byte==NSNotFound) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint32_t renderSide=1;
    if (!line.extra && stop.character==NSMaxRange(line.characters) && stop.character<text.length) renderSide=0;
    meta[0]=p.positionLease; meta[1]=CjguiPositionStopId(line,ordinal); meta[2]=byte;
    meta[3]=renderSide; meta[4]=stop.branch; meta[5]=line.extra ? UINT64_MAX : line.glyphs.location;
    meta[6]=valueCharacter; meta[7]=boundary;
    rect[0]=visual.origin.x+p.textRect.origin.x+stop.x;
    rect[1]=visual.origin.y+p.textRect.origin.y+line.rect.origin.y;
    rect[2]=1.0; rect[3]=line.rect.size.height;
    return CJGUI_INTERNAL_RENDERER_OK;
}
CjguiInternalRendererStatus cjgui_internal_renderer_text_position_v1(
    uint64_t session, uint64_t nodeId, uint64_t expectedSceneVersion, uint32_t op,
    int64_t displayByte, uint32_t side, uint64_t lease, uint64_t id, uint32_t direction,
    double x, double y, uint64_t *meta, double *rect) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceTextPositionDispatchSync(session, nodeId, ^{ status=cjgui_internal_renderer_text_position_v1(
            session,nodeId,expectedSceneVersion,op,displayByte,side,lease,id,direction,x,y,meta,rect); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    BOOL timing = ctx && !ctx.destroyed && ctx.view && ctx.diagnosticTimingEnabled;
    uint64_t before = ctx ? ctx.positionQueryCount : 0;
    uint64_t started = timing ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    CjguiInternalRendererStatus status = CjguiTextPositionImpl(session,nodeId,
        expectedSceneVersion,op,displayByte,side,lease,id,direction,x,y,meta,rect);
    if (timing && ctx.positionQueryCount != before) {
        ctx.positionQueryNanoseconds = CjguiSaturatingAddU64(ctx.positionQueryNanoseconds,
            CjguiDiagnosticMonotonicNanoseconds() - started);
    }
    CjguiPublishDiagnosticScalarSnapshot(ctx);
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_position_stats_v1(uint64_t session,uint64_t *counts) {
    if (!counts) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status=cjgui_internal_renderer_text_position_stats_v1(session,counts);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    counts[0]=ctx.positionPrepareCount; counts[1]=ctx.positionQueryCount;
    counts[2]=ctx.positionLineBuildCount; counts[3]=ctx.positionCacheHitCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// ---- 版本化停靠点查询（Astra：旧 byte+affinity 查询只是兼容投影） ----
// resolve：把 (displayByte, sideIn) 解析为该 accepted 排版内的停靠点。跨 FFI 的
// 分支语义统一为**渲染侧**（0=Upstream 上一折出行末 / 1=Downstream 本行 /
// 2=AUTO）；primary/alternate 只是解析器内部的枚举事实（alternate 独有条目
// 同样是一次合法停靠，不压缩也不解释为 Upstream）。sideIn=Up 且字节是软折行
// 边界 ⇒ 按上一折出行的虚拟行末停靠点解析。
CjguiInternalRendererStatus
cjgui_internal_renderer_text_stop_resolve(uint64_t session, uint64_t nodeId,
                                           int64_t displayByte, uint32_t branchIn,
                                           uint64_t expectedSceneVersion,
                                           uint32_t *outByte, uint32_t *outBranch,
                                           uint32_t *outLineFirstChar,
                                           uint32_t *outLineLength, double *outX) {
    if (!outByte || !outBranch || !outLineFirstChar || !outLineLength || !outX) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outByte=0; *outBranch=0; *outLineFirstChar=0; *outLineLength=0; *outX=0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status=cjgui_internal_renderer_text_stop_resolve(session,nodeId,displayByte,branchIn,
                expectedSceneVersion,outByte,outBranch,outLineFirstChar,outLineLength,outX);
        });
        return status;
    }
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,0,displayByte,branchIn,0,0,0,0,0,m,r);
    if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
    CJGuiInternalSession *ctx=CjguiLookupSession(session);
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId!=nodeId) continue;
        CjguiPositionLine *line=nil; NSUInteger ordinal=0;
        st=CjguiPositionResolve(node.preparedTextLayout,m[6],m[3],m[0],m[1],&line,&ordinal);
        if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
        *outLineFirstChar=(uint32_t)line.characters.location;
        *outLineLength=(uint32_t)line.characters.length;
        break;
    }
    *outByte=(uint32_t)m[2]; *outBranch=(uint32_t)m[3]; *outX=r[0]; return st;
}

// 停靠点邻位（版本化）：从 (displayByte, branchIn) 的**当前停靠点**出发取
// 视觉左/右邻位；同行内按合并显示序（含 alternate 独有条目）取相邻条目；行端
// 跨行按硬/软换行规则；已证实排版边缘透传 (原字节, 原分支)。落点字节=簇边界。
CjguiInternalRendererStatus
cjgui_internal_renderer_text_stop_neighbor(uint64_t session, uint64_t nodeId,
                                            int64_t displayByte, uint32_t branchIn,
                                            uint32_t left, uint64_t expectedSceneVersion,
                                            uint32_t *outByte, uint32_t *outBranch) {
    if (!outByte || !outBranch) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,2,displayByte,branchIn,0,0,left ? 0 : 1,0,0,m,r);
    *outByte=(uint32_t)m[2]; *outBranch=(uint32_t)m[3]; return st;
}

// Pure text service (no session, no scene): the user-perceived character
// (extended grapheme cluster) CONTAINING a given byte offset, answered in the
// same UTF-8 byte domain the caller edits in. Platform truth is
// CFStringGetRangeOfComposedCharactersAtIndex over the decoded string; on this
// OS it returns full extended clusters for the acceptance corpus (combining
// accent, ZWJ family [1,9), regional-indicator pair, emoji modifier, surrogate
// pairs -- measured /tmp probe 2026-09-29). The byte<->UTF-16 mapping is walked
// explicitly here so the answer never depends on the caller's unit convention.
// A status other than OK means NO cluster can be named; the caller must keep
// the text and report the named state, never clamp.
CjguiInternalRendererStatus
cjgui_internal_renderer_grapheme_cluster_range(const char *utf8, uint64_t declaredLength,
                                               uint64_t offsetByte,
                                               uint64_t *outStartByte, uint64_t *outEndByte) {
    if (!utf8 || !outStartByte || !outEndByte) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outStartByte = 0;
    *outEndByte = 0;
    if (offsetByte >= declaredLength) {
        // One-past-the-end (or beyond) has no containing cluster; the caller
        // probes the byte on the consumed side (t-1 for backspace).
        return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;
    }
    if (strlen(utf8) != declaredLength) {
        // An embedded NUL truncated the C string: buffer and declared length
        // disagree, so no boundary can be proven for this text.
        return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    NSString *text = [NSString stringWithUTF8String:utf8];
    if (!text) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    // One walk builds the byte<->UTF-16 alignment and finds the scalar that
    // CONTAINS the offset byte (a mid-scalar offset resolves to its own
    // scalar's cluster -- same contract as CF at a mid-surrogate-pair index).
    uint64_t bytePos = 0;
    uint64_t utf16Pos = 0;
    uint64_t offsetUtf16 = 0;
    BOOL found = NO;
    while (bytePos < declaredLength) {
        uint8_t lead = (uint8_t)utf8[bytePos];
        int scalarBytes = 0;
        int utf16Units = 0;
        if (lead < 0x80) { scalarBytes = 1; utf16Units = 1; }
        else if ((lead & 0xE0) == 0xC0) { scalarBytes = 2; utf16Units = 1; }
        else if ((lead & 0xF0) == 0xE0) { scalarBytes = 3; utf16Units = 1; }
        else if ((lead & 0xF8) == 0xF0) { scalarBytes = 4; utf16Units = 2; }
        else return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
        if (bytePos + (uint64_t)scalarBytes > declaredLength) {
            return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
        }
        for (int k = 1; k < scalarBytes; k++) {
            if (((uint8_t)utf8[bytePos + k] & 0xC0) != 0x80) {
                return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
            }
        }
        if (offsetByte >= bytePos && offsetByte < bytePos + (uint64_t)scalarBytes) {
            offsetUtf16 = utf16Pos;
            found = YES;
        }
        bytePos += (uint64_t)scalarBytes;
        utf16Pos += (uint64_t)utf16Units;
    }
    if (utf16Pos != (uint64_t)text.length) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    if (!found) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(
        (__bridge CFStringRef)text, (CFIndex)offsetUtf16);
    if (cluster.location < 0 || cluster.length <= 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // Second walk maps the cluster's UTF-16 bounds back to byte offsets.
    uint64_t startByte = UINT64_MAX;
    uint64_t endByte = UINT64_MAX;
    bytePos = 0;
    utf16Pos = 0;
    while (bytePos <= declaredLength) {
        if (utf16Pos == (uint64_t)cluster.location) startByte = bytePos;
        if (utf16Pos == (uint64_t)(cluster.location + cluster.length)) {
            endByte = bytePos;
            break;
        }
        if (bytePos == declaredLength) break;
        uint8_t lead = (uint8_t)utf8[bytePos];
        int scalarBytes = (lead < 0x80) ? 1 : ((lead & 0xE0) == 0xC0) ? 2
            : ((lead & 0xF0) == 0xE0) ? 3 : ((lead & 0xF8) == 0xF0) ? 4 : 0;
        if (scalarBytes == 0 || bytePos + (uint64_t)scalarBytes > declaredLength) {
            return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
        }
        utf16Pos += (uint64_t)((lead & 0xF8) == 0xF0 ? 2 : 1);
        bytePos += (uint64_t)scalarBytes;
    }
    if (startByte == UINT64_MAX || endByte == UINT64_MAX || endByte <= startByte) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outStartByte = startByte;
    *outEndByte = endByte;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Declare the product's DRAWN text caret, so IME geometry can be answered from what is
// actually on screen. A self-drawn editor's caret is not an NSTextView; without this the
// client can only fall back to the hidden input proxy, which anchors the candidate window
// at the proxy instead of the visible caret (measured: PHAROS_FIRST_RECT_FALLBACK on both
// visual and source mode).
// Diagnostic: what does the renderer actually hold for an image node? "The node is in the
// scene" and "a texture is bound" are different facts, and an image that never paints is
// exactly the case where they differ.
// The window number of this session's window: a capture must be able to name the window it wants
// instead of relying on "which window is frontmost", which silently produced all-black images.
// Ask the framework to cancel the composition in progress -- the SAME path a focus change uses.
// This separates "does the cancel send discardMarkedText" from "which user action triggers it":
// a mouse-down ends the composition in the input method before the framework's cancel can run, so
// the only way to observe the mechanism is to invoke it while the composition is still live.
CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composition(uint64_t session, int32_t *outHadMarked, int32_t *outCancelReturned) {
    if (!outHadMarked || !outCancelReturned) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outHadMarked = 0;
    *outCancelReturned = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    __block int32_t hadMarked = 0;
    void (^cancel)(void) = ^{
        id proxy = ctx.composableSceneOverlay.inputProxy;
        if (!proxy) return;
        hadMarked = [proxy hasMarkedText] ? 1 : 0;
        [(CJGuiInternalComposableInputProxy *)proxy cancelMarkedText];
    };
    if ([NSThread isMainThread]) { cancel(); } else { dispatch_sync(dispatch_get_main_queue(), cancel); }
    *outHadMarked = hadMarked;
    *outCancelReturned = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_window_number(uint64_t session, int64_t *outNumber) {
    if (!outNumber) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNumber = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.view.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    *outNumber = (int64_t)ctx.view.window.windowNumber;
    return CJGUI_INTERNAL_RENDERER_OK;
}
