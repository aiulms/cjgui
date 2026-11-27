// 失败候选保旧反例（issue 04745be1 §11.4c）：几何/纹理失效的候选被拒绝时，
// 旧正文、accepted 版本、画面（纹理键 + 投影节点身份）与阅读锚必须原样保留，
// 随后一个合法更新能正常结算。走真实 session/overlay/NSWindow 提交路径，
// 不手工清 pending、不重投失败候选、不取消断言。
//
// 拒绝腿用 commit_geometry_count（staged 几何索引数 != 节点数）这一真实校验：
// 它在 CjguiCommitComposableSceneOnMain 的 promotion 边界之前返回 INTERNAL_ERROR，
// 因此 accepted 场景、输入代理正文与按 semantic 键存储的阅读偏移都不应被触碰。
// 画面身份以 accepted 节点的纹理缓存键 + view 投影数组断言（无窗口原生契约，
// 与 viewport-mapping 夹具同一证据边界，不冒充 GPU 像素）。
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, n) do { BOOL ok = (c); \
    fprintf(stderr, "failure_preserves case=%s result=%s\n", n, ok ? "PASS" : "FAIL"); \
    if (!ok) failures++; } while (0)

static NSString *numberedBody(NSUInteger lines) {
    NSMutableString *body = [NSMutableString stringWithCapacity:lines * 70];
    for (NSUInteger i = 0; i < lines; i++) {
        [body appendFormat:@"line %04lu abcdefghijklmnopqrstuvwxyz0123456789 ABCDEFGHIJKLMNOPQRSTUV\n",
            (unsigned long)i];
    }
    return body;
}

static NSUInteger lineStart(NSString *body, NSUInteger line) {
    NSString *tag = [NSString stringWithFormat:@"line %04lu ", (unsigned long)line];
    NSRange r = [body rangeOfString:tag];
    return r.location == NSNotFound ? NSNotFound : r.location;
}

static CJGuiInternalComposableSceneNode *makeNode(NSString *body, uint32_t version, uint64_t nodeId) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    CjguiInternalRendererComposableNode raw = {0};
    raw.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    raw.nodeId = nodeId; raw.resourceId = 11; raw.projectionVersion = version;
    raw.x = 0; raw.y = 0; raw.width = 680; raw.height = 5200;
    raw.clipX = 0; raw.clipY = 0; raw.clipWidth = 680; raw.clipHeight = 500;
    raw.fontSize = 13; raw.textAlpha = 1; raw.isInteractive = 1;
    node.node = raw; node.index = 0; node.value = body;
    node.styleRunsSignature = @""; node.textTextureCacheKey = @"";
    node.semanticId = @"failure-preserves-doc";
    return node;
}

static void stageScene(CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node,
    uint64_t version, NSUInteger geometryCount) {
    ctx.stagedComposableNodes = [NSMutableArray arrayWithObject:node];
    ctx.stagedComposableSceneVersion = version;
    ctx.stagedComposableDataTransferItems = [NSMutableArray array];
    ctx.stagedComposableDataTransferVersion = version;
    ctx.stagedComposableGeometryIndices = geometryCount == 0
        ? [NSMutableIndexSet indexSet]
        : [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, geometryCount)];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr, "failure_preserves no_metal\n"); return 2; }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];

        NSString *body1 = numberedBody(240);
        // 合法更新只改中段一行，行数/extent 不变，阅读锚 400 仍合法。
        NSString *body2 = [body1 stringByReplacingOccurrencesOfString:@"line 0120 abc"
            withString:@"line 0120 EDITED abc"];
        CHECK(![body1 isEqualToString:body2], "bodies_differ");

        CJGuiInternalSession *ctx = [CJGuiInternalSession new];
        ctx.view = [[CJGuiInternalMetalView alloc] initWithFrame:NSMakeRect(0, 0, 680, 500)
            device:device commandQueue:[device newCommandQueue]];
        ctx.composableNodes = [NSMutableArray array];
        ctx.stagedComposableNodes = [NSMutableArray array];
        ctx.composableTextStyleRunsRaw = [NSMutableDictionary dictionary];
        CJGuiInternalComposableSceneOverlay *overlay = [[CJGuiInternalComposableSceneOverlay alloc]
            initWithFrame:NSMakeRect(0, 0, 680, 500) session:ctx];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 680, 500)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView = overlay;
        ctx.window = window;
        ctx.composableSceneOverlay = overlay;

        // ----  accepted V1  ----
        CJGuiInternalComposableSceneNode *node1 = makeNode(body1, 1, 901);
        stageScene(ctx, node1, 1, 0);
        uint64_t token = CjguiAllocateSession(ctx);
        CHECK(token != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN &&
            CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK,
            "v1_accepted");
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        [overlay focusNode:node1 enqueue:NO];
        [overlay positionInputProxyForNode:node1];
        const CGFloat anchor = 400.0;
        [overlay setMultilineScrollOffset:anchor forNode:node1];

        CJGuiInternalComposableSceneNode *accepted1 = ctx.composableNodes.firstObject;
        NSArray *viewNodes1 = ctx.view.composableNodes;
        NSString *key1 = CjguiComposableTextTextureKey(accepted1, 1.0, 1.0,
            accepted1.value, NSMakeRect(0, 0, 680, 500));
        NSString *proxyBody1 = overlay.inputProxy.textStorage.string;
        CHECK(ctx.composableSceneVersion == 1 && [accepted1.value isEqualToString:body1],
            "v1_body_and_version");
        CHECK([overlay multilineScrollOffsetForNode:accepted1] == anchor &&
            accepted1.multilineTextureScroll == anchor, "v1_reading_anchor_set");
        CHECK([proxyBody1 isEqualToString:body1], "v1_input_proxy_body");

        // ----  rejected candidate V2: geometry count mismatch  ----
        CJGuiInternalComposableSceneNode *node2 = makeNode(body2, 2, 901);
        stageScene(ctx, node2, 2, 2); // 2 geometry indices vs 1 node -> commit_geometry_count
        CjguiInternalRendererStatus rejected = CjguiCommitComposableSceneOnMain(token);
        fprintf(stderr, "rejected_status=%u (INTERNAL_ERROR=%u) candidate_body_len=%lu\n",
            (unsigned)rejected, (unsigned)CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            (unsigned long)body2.length);
        CHECK(rejected == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, "invalid_candidate_explicitly_rejected");

        // 拒绝后不得触碰任何旧权威；不做任何清理/重投。
        CHECK(ctx.composableSceneVersion == 1, "old_version_preserved");
        CHECK(ctx.composableNodes.firstObject == accepted1, "old_accepted_node_identity_preserved");
        CHECK([accepted1.value isEqualToString:body1], "old_body_preserved");
        CHECK(ctx.view.composableNodes == viewNodes1, "old_view_projection_preserved");
        NSString *keyAfterReject = CjguiComposableTextTextureKey(accepted1, 1.0, 1.0,
            accepted1.value, NSMakeRect(0, 0, 680, 500));
        CHECK([keyAfterReject isEqualToString:key1], "old_picture_texture_key_preserved");
        CHECK([overlay multilineScrollOffsetForNode:accepted1] == anchor &&
            accepted1.multilineTextureScroll == anchor, "old_reading_anchor_preserved");
        CHECK([overlay.inputProxy.textStorage.string isEqualToString:body1],
            "old_input_proxy_body_preserved");
        CHECK([overlay activeFocusableNode] == accepted1, "old_focus_preserved");

        // 旧画面几何仍可只读查询且不滚动阅读视口。
        NSUInteger mid = lineStart(body1, 120);
        NSRect midRect = [overlay candidateRectForCharacterRange:NSMakeRange(mid, 0)
            actualRange:NULL answered:NULL];
        CHECK(!NSIsEmptyRect(midRect) &&
            fabs([overlay multilineScrollOffsetForNode:accepted1] - anchor) < 0.001,
            "old_picture_query_still_answers_without_scroll");

        // ----  legal update V3 settles  ----
        // 合法重建用新的 transient nodeId(902)、同一 semantic/resource 身份：
        // 这正是 multilineViewportKeyForNode 的语义键保留契约（同对象重建保留阅读锚），
        // 与 active 节点同 id 重投影时的 positionInputProxy 重立滚动相区分（后者由
        // 真实 reader 链覆盖）。若仍用 901，setNodesFromProjection 会把它当 active
        // 替换并重定位输入代理，按布局重立偏移，那不是本反例要测的保旧/语义保留。
        CJGuiInternalComposableSceneNode *node3 = makeNode(body2, 3, 902);
        stageScene(ctx, node3, 3, 0);
        CjguiInternalRendererStatus settled = CjguiCommitComposableSceneOnMain(token);
        fprintf(stderr, "settled_status=%u version_after=%llu\n",
            (unsigned)settled, (unsigned long long)ctx.composableSceneVersion);
        CHECK(settled == CJGUI_INTERNAL_RENDERER_OK && ctx.composableSceneVersion == 3,
            "legal_update_settles");
        CGFloat anchorAfterCommit = [overlay multilineScrollOffsetForNode:node3];
        fprintf(stderr, "anchor_after_commit_before_projection=%.2f activeAnchor=%d anchorChar=%lu\n",
            anchorAfterCommit, (int)overlay.activeTextHasScrollAnchor,
            (unsigned long)overlay.activeTextScrollAnchorCharacter);
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        CJGuiInternalComposableSceneNode *accepted3 = ctx.composableNodes.firstObject;
        CHECK([accepted3.value isEqualToString:body2], "new_body_settled");
        NSString *key3 = CjguiComposableTextTextureKey(accepted3, 1.0, 1.0,
            accepted3.value, NSMakeRect(0, 0, 680, 500));
        CHECK(![key3 isEqualToString:key1], "new_picture_texture_key_settled");
        // 同一 semantic/resource 身份：合法正文更新不机械清空阅读锚。
        CGFloat anchor3 = [overlay multilineScrollOffsetForNode:accepted3];
        fprintf(stderr, "anchor_after_legal=%.2f\n", anchor3);
        CHECK(fabs(anchor3 - anchor) < 0.001, "reading_anchor_retained_across_legal_update");
        [overlay focusNode:accepted3 enqueue:NO];
        [overlay positionInputProxyForNode:accepted3];
        CHECK([overlay.inputProxy.textStorage.string isEqualToString:body2],
            "new_input_proxy_body_settled");

        CjguiReleaseSession(token);
        [window setContentView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 680, 500)]];
        fprintf(stderr, "failure_preserves failures=%d\n", failures);
        return failures ? 1 : 0;
    }
}