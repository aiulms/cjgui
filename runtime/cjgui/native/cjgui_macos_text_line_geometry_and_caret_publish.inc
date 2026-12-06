#ifdef CJGUI_INTERNAL_TESTING
// Test-only wheel-region query. It runs the SAME production routing rule as
// `routeScrollAtPoint` (topmost scroll area or wheelScrollable container whose
// rect and clip contain the point) and reports the owner instead of enqueuing an
// event, so a probe can assert ownership before/after a displacement without a
// platform gesture. "No owner" is an OK result with node id 0; a missing staged
// scene is named, never reported as "nothing owns the wheel".
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scroll_owner_at_point(uint64_t session, double x, double y,
                                                              uint64_t *outNodeId, uint32_t *outIsScrollArea,
                                                              uint32_t *outWheelScrollable) {
    if (!outNodeId || !outIsScrollArea || !outWheelScrollable) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNodeId = 0;
    *outIsScrollArea = 0;
    *outWheelScrollable = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!overlay) {
            status = CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
            return;
        }
        CJGuiInternalComposableSceneNode *owner =
            [overlay scrollNodeContainingPoint:NSMakePoint((CGFloat)x, (CGFloat)y)];
        if (owner) {
            *outNodeId = owner.node.nodeId;
            *outIsScrollArea =
                owner.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ? 1u : 0u;
            *outWheelScrollable = owner.node.wheelScrollable != 0 ? 1u : 0u;
        }
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}
#endif
// 2026-09-26(B2):accepted 文本几何出口 —— **完全照 :12573 `cjgui_internal_renderer_node_rect` 同族同形**
// (session → CjguiLookupSession → ctx.destroyed/ctx.view 检查 → ctx.composableSceneOverlay.nodes
//  按 node.node.nodeId 匹配 → 写 C 出参 → 具名状态码)。几何取自**已持留的 accepted 排版产物**,
//  查询**不新建布局 / 不重排**;失败一律**具名**,绝不静默零矩形。
// 2026-09-26(B2/B3):**逐行选择框** —— 按视觉行枚举范围覆盖的矩形(选择覆盖层用)。
// 只读既有 TextKit 布局(lineFragmentRectForGlyphAtIndex / locationForGlyphAtIndex),**不重排**。
// 因仓颉 `inout` 只接受 CType,出口拆为"计数(标量)+ 分量(标量)"两个函数。
// 2026-09-30(M1,夜间位置身份):三层修正——
// ① 单次查询内验身份:`expectedSceneVersion` 与命中/caret 同票(0=兼容旧调用),
//    staged 场景已前进 ⇒ SCENE_STALE 具名拒绝,不得拿旧字节查新排版;
// ② 入参是 UTF-8 display byte:先严格边界检查(越界/劈开标量 ⇒ 具名
//    TEXT_RANGE_INVALID(34),不钳制洗白),再精确换算 UTF-16 character index;
//    旧实现把字节直接喂 `glyphIndexForCharacterAtIndex`,CJK(3字节)处逐行错位;
// ③ 选区矩形改用 Apple 选区绘制原语 `enumerateEnclosingRectsForGlyphRange:`
//    (NSTextView 同源):首行从选区起点到行尾、中间行整行、末行从行首到选区
//    终点,bidi 一行多矩形由平台给出;旧实现行内右端取 lastInLine,选区终点
//    从未参与右边界。

static int32_t CjguiTextLineRectsCore(uint64_t session, uint64_t nodeId, int64_t startByte,
                                      int64_t endByte, int32_t maxRects,
                                      uint64_t expectedSceneVersion, int32_t *outCount,
                                      double *outRects) {
    if (!outCount || maxRects <= 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (expectedSceneVersion != 0 && ctx.composableSceneVersion != expectedSceneVersion) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (startByte < 0 || endByte < startByte) {
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId != nodeId) continue;
        // 与绘制路径同源的**权威文字**：焦点输入节点的正文在隐藏代理
        // （inputProxy.string，kind-51 编辑即时反映）；非输入/非焦点节点用
        // staged 值。曾直接读 staged/持留旧值——编辑后立即按键字节越界。
        NSString *text = CjguiComposableGpuTextValue(node);
        if (CjguiStagedNodeIsFocusedInput(ctx, node)) {
            NSString *proxyText = ctx.composableSceneOverlay.inputProxy.string;
            if (proxyText.length > 0) {
                text = proxyText;
            }
        }
        CjguiPreparedTextNodeLayout *prepared = node.preparedTextLayout;
        if (getenv("CJGUI_TRACE_NEIGHBOR")) {
            fprintf(stderr, "NEIGHBOR_FRESH node=%llu valueLen=%lu preparedLen=%lu match=%d\n",
                (unsigned long long)nodeId, (unsigned long)text.length,
                (unsigned long)(prepared ? prepared.storage.length : 0),
                (int)(prepared != nil && [prepared.storage.string isEqualToString:text]));
        }
        if (!prepared || !prepared.layoutManager || !prepared.container ||
            ![prepared.storage.string isEqualToString:text]) {
            NSData *decoded = CjguiComposableDecodeStyleRuns(ctx.composableTextStyleRunsRaw[@(nodeId)]);
            prepared = CjguiPrepareTextNodeLayout(node, text, 1.0, decoded, ctx);
            if (!prepared) {
                return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
            }
            node.preparedTextLayout = prepared;
        }
        NSLayoutManager *lm = prepared.layoutManager;
        NSUInteger storageLength = text.length;
        NSUInteger utf8Length = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        const char *utf8 = text.UTF8String;
        if (!utf8 || (uint64_t)startByte > (uint64_t)utf8Length ||
            (uint64_t)endByte > (uint64_t)utf8Length ||
            !CjguiStrictUtf8Boundary(utf8, utf8Length, (NSUInteger)startByte) ||
            !CjguiStrictUtf8Boundary(utf8, utf8Length, (NSUInteger)endByte)) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        }
        // 半开空范围([x,x)):合法零矩形;折叠选区的高亮归 caret 矩形管辖。
        if (startByte == endByte) {
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSUInteger startChar = CjguiComposableUtf16OffsetForByte(utf8, utf8Length, (NSUInteger)startByte);
        NSUInteger endChar = CjguiComposableUtf16OffsetForByte(utf8, utf8Length, (NSUInteger)endByte);
        if (startChar >= endChar || startChar > storageLength || endChar > storageLength) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        }
        // M2 修正（2026-09-30）：整范围 enclosing 枚举返回**联合包围盒**（native
        // 反例：6 行文档 [0,138) 只得 1 矩形），多行选区高亮会塌成一个框。改
        // **逐行片段**调用：每行的选区子范围各枚举一次——平台仍给出每行内
        // bidi 多矩形与真实选区端点，行数完整、部分布局状态不再漏行。
        NSRect visual = CjguiComposableVisualNodeRect(node);
        __block int32_t count = 0;
        NSUInteger walkGlyph = [lm glyphIndexForCharacterAtIndex:MIN(startChar, (int64_t)lm.numberOfGlyphs)];
        if (walkGlyph >= lm.numberOfGlyphs && lm.numberOfGlyphs > 0) walkGlyph = lm.numberOfGlyphs - 1;
        while (walkGlyph < lm.numberOfGlyphs && count < maxRects) {
            NSRange lineGlyphRange = NSMakeRange(0, 0);
            [lm lineFragmentRectForGlyphAtIndex:walkGlyph effectiveRange:&lineGlyphRange];
            NSRange lineCharRange = [lm characterRangeForGlyphRange:lineGlyphRange actualGlyphRange:NULL];
            NSUInteger selStart = MAX(startChar, lineCharRange.location);
            NSUInteger selEnd = MIN(endChar, NSMaxRange(lineCharRange));
            if (selEnd > selStart) {
                NSRange selGlyphs = [lm glyphRangeForCharacterRange:NSMakeRange(selStart, selEnd - selStart)
                                               actualCharacterRange:NULL];
                [lm enumerateEnclosingRectsForGlyphRange:selGlyphs
                                withinSelectedGlyphRange:selGlyphs
                                         inTextContainer:prepared.container
                                              usingBlock:^(NSRect rect, BOOL *stop) {
                    if (count >= maxRects) {
                        *stop = YES; // 容量截断:调用方按既有约定以 count==maxRects 读取 partial。
                        return;
                    }
                    if (outRects) {
                        outRects[count * 4 + 0] = NSMinX(visual) + prepared.textRect.origin.x + NSMinX(rect);
                        outRects[count * 4 + 1] = NSMinY(visual) + prepared.textRect.origin.y + NSMinY(rect);
                        outRects[count * 4 + 2] = NSWidth(rect);
                        outRects[count * 4 + 3] = NSHeight(rect);
                    }
                    count += 1;
                }];
            }
            if (NSMaxRange(lineGlyphRange) == 0 || NSMaxRange(lineGlyphRange) >= lm.numberOfGlyphs) break;
            walkGlyph = NSMaxRange(lineGlyphRange);
        }
        *outCount = count;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

// ≥0 = 行数;负值 = 具名错误(-1 参数 / -10 视图失效 / -11 会话无效 / -17 无此节点 / -18 无持留几何
// / -33 场景版本过期 / -34 范围越界或劈开标量)
int32_t cjgui_internal_renderer_text_line_rect_count(uint64_t session, uint64_t nodeId,
                                                     int64_t startByte, int64_t endByte,
                                                     int32_t maxRects,
                                                     uint64_t expectedSceneVersion) {
    int32_t count = 0;
    int32_t status = CjguiTextLineRectsCore(session, nodeId, startByte, endByte, maxRects,
                                            expectedSceneVersion, &count, NULL);
    if (status == CJGUI_INTERNAL_RENDERER_OK) return count;
    return -status;
}

// 分量:0=x 1=y 2=w 3=h(其余返回 0);仅在 count > index 时有意义。
double cjgui_internal_renderer_text_line_rect_value(uint64_t session, uint64_t nodeId,
                                                    int64_t startByte, int64_t endByte,
                                                    int32_t maxRects, int32_t index,
                                                    int32_t component,
                                                    uint64_t expectedSceneVersion) {
    if (index < 0 || maxRects <= 0 || index >= maxRects) return 0.0;
    if (component < 0 || component > 3) return 0.0;
    double *all = (double *)calloc((size_t)(index + 1) * 4, sizeof(double));
    if (!all) return 0.0;
    int32_t count = 0;
    int32_t status = CjguiTextLineRectsCore(session, nodeId, startByte, endByte, index + 1,
                                            expectedSceneVersion, &count, all);
    double result = (status == CJGUI_INTERNAL_RENDERER_OK && index < count)
        ? all[index * 4 + component] : 0.0;
    free(all);
    return result;
}

int32_t cjgui_internal_renderer_text_geometry_caret(uint64_t session, uint64_t nodeId,
                                                    int64_t displayByte, double caretWidthPt,
                                                    uint64_t expectedSceneVersion,
                                                    uint32_t affinity,
                                                    double *outX, double *outY, double *outWidth,
                                                    double *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,0,displayByte,affinity,0,0,0,0,0,m,r);
    *outX=r[0]; *outY=r[1]; *outWidth=caretWidthPt; *outHeight=r[3]; return st;
}

// M2（2026-09-30，视觉导航）：从同一 accepted 持留排版取**真实插入点**并求视觉
// 左/右邻位。平台事实 = `getLineFragmentInsertionPointsForCharacterAtIndex:`
// （caret 所在视觉行的主插入点组，inDisplayOrder=YES），按几何 x 找严格相邻的
// 插入点；本行没有（行首/行尾）⇒ 落到相邻视觉行的端点插入点。bidi 行的位置组
// 由平台给出，不自研重排；软折行两侧因插入点几何不同天然可分。每行扫描上限
// `CjguiVisualNavMaxLinePositions`，超限具名 VISUAL_NAV_UNSUPPORTED（不静默截断
// 半行）。返回邻位所在**簇边界**的 UTF-8 字节：左移=簇末（下游、affinity 1），
// 右移=簇首（上游、affinity 0）——与 NSTextView「箭头按视觉邻位、停在簇边界」
// 一致，由下方 NSTextView 对照测试核。邻位与原字节相同 ⇒ 已证实的可视边界。
// 身份：单次查询内验 expectedSceneVersion（0=兼容旧调用）。

CjguiInternalRendererStatus
cjgui_internal_renderer_text_visual_neighbor(uint64_t session, uint64_t nodeId,
                                             int64_t displayByte, uint32_t left,
                                             uint64_t expectedSceneVersion,
                                             uint32_t caretAffinity,
                                             uint32_t *outNeighborByte, uint32_t *outAffinity) {
    if (!outNeighborByte || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,2,displayByte,caretAffinity,0,0,left ? 0 : 1,0,0,m,r);
    *outNeighborByte=(uint32_t)m[2]; *outAffinity=(uint32_t)m[3]; return st;
}



static uint64_t CjguiReportTextPositionWork(CjguiPreparedTextNodeLayout *layout,
    CjguiTextPositionWork work, uint64_t started) {
    CJGuiInternalSession *ctx = layout.diagnosticSession;
    switch (work) {
        case CjguiTextPositionCacheHit:
            ctx.positionCacheHitCount = CjguiSaturatingAddU64(ctx.positionCacheHitCount, 1);
            break;
        case CjguiTextPositionBuildStarted:
            return ctx.diagnosticTimingEnabled ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        case CjguiTextPositionBuilt:
            ctx.positionLineBuildCount = CjguiSaturatingAddU64(ctx.positionLineBuildCount, 1);
            if (started) ctx.positionLineBuildNanoseconds = CjguiSaturatingAddU64(
                ctx.positionLineBuildNanoseconds, CjguiDiagnosticMonotonicNanoseconds() - started);
            break;
    }
    return 0;
}

static CjguiInternalRendererStatus CjguiPositionResolve(CjguiPreparedTextNodeLayout *layout,
    NSUInteger character, uint32_t side, uint64_t lease, uint64_t stop,
    CjguiPositionLine **line, NSUInteger *ordinal) {
    return CjguiTextLayoutResolvePosition(layout, character, side, lease, stop, line, ordinal,
        CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiPositionLineForGlyph(CjguiPreparedTextNodeLayout *layout,
    NSUInteger glyph, BOOL extra, CjguiPositionLine **line) {
    return CjguiTextLayoutLineForGlyph(layout, glyph, extra, line, CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiPositionAdjacentLine(CjguiPreparedTextNodeLayout *layout,
    CjguiPositionLine *line, BOOL forward, CjguiPositionLine **adjacent, BOOL *boundary) {
    return CjguiTextLayoutAdjacentLine(layout, line, forward, adjacent, boundary, CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiCandidateCaretRect(
    CJGuiInternalComposableSceneNode *node, int64_t localByte, uint32_t affinity, NSRect *outRect) {
    if (outRect) *outRect = NSZeroRect;
    CjguiPreparedTextNodeLayout *p = node.preparedTextLayout;
    NSString *text = node.value ?: @"";
    NSUInteger length = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (!outRect || localByte < 0 || (uint64_t)localByte > length ||
        !CjguiStrictUtf8Boundary(text.UTF8String, length, (NSUInteger)localByte))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!p || ![p.storage.string isEqualToString:text]) {
        if (NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node),CjguiComposableVisualClipBounds(node))) ||
            (text.length > 0 && NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node,text))))
            return CJGUI_INTERNAL_RENDERER_OK;
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    NSUInteger character = CjguiComposableUtf16OffsetForByte(text.UTF8String, length, (NSUInteger)localByte);
    if (!CjguiPositionIsBoundary(text, character)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiPositionLine *line = nil; NSUInteger ordinal = 0;
    CjguiInternalRendererStatus status = CjguiPositionResolve(p, character, affinity, 0, 0, &line, &ordinal);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    const CjguiPositionStop *stops = line.stops.bytes;
    NSRect paintLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && !line.extra
        ? CjguiPreparedTextDecorationLine(p, line.glyphs, line.rect) : line.rect;
    *outRect = NSMakeRect(p.textRect.origin.x + stops[ordinal].x,
        p.textRect.origin.y + NSMinY(paintLine), 1.5, NSHeight(paintLine));
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiPublishAcceptedCaretValue(CJGuiInternalSession *ctx) {
    if (!CjguiIsMainThread() || !ctx || !ctx.rendererSessionToken ||
        ctx.rendererSessionToken>kCjguiSessionCapacity) return;
    CjguiAcceptedCaretValue value={0};
    CjguiCandidateCaretProjection *caret=ctx.acceptedCaretProjection;
    if (!ctx.destroyed && !ctx.closeRequested && ctx.view && caret.present && caret.usesByteOffset) {
        for (CJGuiInternalComposableSceneNode *node in ctx.view.composableNodes) {
            if (node.node.nodeId!=(uint64_t)caret.nodeId) continue;
            CjguiPreparedTextNodeLayout *p=node.preparedTextLayout;
            NSString *text=node.value ?: @"";
            NSUInteger bytes=[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if (!p || ![p.storage.string isEqualToString:text] || caret.localByte<0 ||
                (uint64_t)caret.localByte>bytes || !CjguiStrictUtf8Boundary(text.UTF8String,bytes,caret.localByte)) break;
            NSUInteger character=CjguiComposableUtf16OffsetForByte(text.UTF8String,bytes,caret.localByte);
            CjguiPositionLine *line=nil; NSUInteger ordinal=0;
            if (CjguiPositionResolve(p,character,caret.affinity,0,0,&line,&ordinal)!=CJGUI_INTERNAL_RENDERER_OK) break;
            const CjguiPositionStop *stops=line.stops.bytes;
            NSRect visual=CjguiComposableVisualNodeRect(node), clip=CjguiComposableVisualClipBounds(node);
            NSRect rect=NSMakeRect(visual.origin.x+p.textRect.origin.x+stops[ordinal].x,
                visual.origin.y+p.textRect.origin.y+line.rect.origin.y,1.5,line.rect.size.height);
            value.valid=!NSIsEmptyRect(rect); value.generation=ctx.sessionGeneration;
            value.scene=ctx.composableSceneVersion; value.resize=ctx.resizeVersion;
            value.node=node.node.nodeId; value.byte=caret.localByte; value.affinity=caret.affinity;
            value.meta[0]=value.generation; value.meta[1]=value.scene; value.meta[2]=value.node;
            value.meta[3]=value.byte; value.meta[4]=value.affinity; value.meta[5]=p.positionLease;
            value.meta[6]=CjguiPositionStopId(line,ordinal);
            value.meta[7]=(!line.extra && stops[ordinal].character==NSMaxRange(line.characters) &&
                stops[ordinal].character<text.length) ? 0 : 1;
            value.meta[8]=value.resize;
            double scale=ctx.view.window.backingScaleFactor ?: 1.0;
            memcpy(&value.meta[9],&scale,sizeof(scale));
            value.meta[10]=!NSIsEmptyRect(NSIntersectionRect(rect,clip));
            value.meta[11]=ctx.ownedTextSessionBindingEpoch;
            CJGuiInternalComposableSceneNode *linked=CjguiCaretPrefixAcceptedNode(ctx,caret.originSnapshot);
            if (linked==node && caret.originReceipt.length==16*sizeof(int64_t)) {
                const int64_t *origin=caret.originReceipt.bytes;
                value.meta[12]=origin[0];value.meta[13]=origin[11];value.meta[14]=origin[10];
                value.meta[15]=ctx.view.frameIndex;
            }
            value.rect[0]=rect.origin.x; value.rect[1]=rect.origin.y;
            value.rect[2]=rect.size.width; value.rect[3]=rect.size.height;
            value.rect[4]=clip.origin.x; value.rect[5]=clip.origin.y;
            value.rect[6]=clip.size.width; value.rect[7]=clip.size.height;
            if (caret.semanticIdentity.length==sizeof(value.semantic)) {
                memcpy(value.semantic,caret.semanticIdentity.bytes,sizeof(value.semantic));value.hasSemantic=YES;
            }
            break;
        }
    }
    pthread_mutex_lock(&gCjguiAcceptedCaretValueLock);
    gCjguiAcceptedCaretValues[ctx.rendererSessionToken-1]=value;
    pthread_mutex_unlock(&gCjguiAcceptedCaretValueLock);
    CjguiTraceAcceptedCaretInstalledLink(ctx,ctx.view.frameIndex);
}
