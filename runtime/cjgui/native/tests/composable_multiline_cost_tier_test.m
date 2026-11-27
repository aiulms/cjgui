// 普通长文成本档（issue 04745be1 §11.4d）：固定一档约 128KiB 的普通长文，
// 先声明字节数/行数/字体/宽度，再做有限的中段编辑、滚动、切换/返回对照，
// 复用现有计数（positionPrepareCount、multilineLayoutBuildCount/FullLayoutCount/
// CacheHighWater、activeTextLayoutTrace 的 ensure 次数/耗时/firstUnlaid、
// drawMultilineNode 的 outLayoutMicros/outGlyphs）记录准备/布局次数与耗时、
// 窗口反馈（可见字形数）、RSS 和一次短静置。
//
// 回答两个问题（用数据，不预设结论）：
//   1) 连续布局是否被重复放到每帧：同一滚动偏移重复 draw，看 layoutMicros 与
//      boundingEnsureCount/firstUnlaidBefore 是否每次重新布局。
//   2) 滚动缓存是否无界增长：multilineLayoutCache 上限 16（源码 28767），
//      阅读偏移 absent 保留上限 128（源码 29030）；实测 count/highWater。
// 不新增常开 trace，不扩 GiB 工程。原 A/B 合成负载与慢/失败样本保留在别处。
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <mach/mach.h>

static int failures;
#define CHECK(c, n) do { BOOL ok = (c); \
    fprintf(stderr, "cost_tier case=%s result=%s\n", n, ok ? "PASS" : "FAIL"); \
    if (!ok) failures++; } while (0)

static uint64_t residentBytes(void) {
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
        return (uint64_t)info.resident_size;
    return 0;
}

static NSString *numberedBody(NSUInteger lines) {
    NSMutableString *body = [NSMutableString stringWithCapacity:lines * 70];
    for (NSUInteger i = 0; i < lines; i++) {
        [body appendFormat:@"line %04lu abcdefghijklmnopqrstuvwxyz0123456789 ABCDEFGHIJKLMNOPQRSTUV\n",
            (unsigned long)i];
    }
    return body;
}

static CJGuiInternalComposableSceneNode *makeNode(NSString *body, uint32_t version,
    uint64_t nodeId, NSString *semantic) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    CjguiInternalRendererComposableNode raw = {0};
    raw.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    raw.nodeId = nodeId; raw.resourceId = 11; raw.projectionVersion = version;
    raw.x = 0; raw.y = 0; raw.width = 680; raw.height = 30000;
    raw.clipX = 0; raw.clipY = 0; raw.clipWidth = 680; raw.clipHeight = 500;
    raw.fontSize = 13; raw.textAlpha = 1; raw.isInteractive = 1;
    node.node = raw; node.index = 0; node.value = body;
    node.styleRunsSignature = @""; node.textTextureCacheKey = @"";
    node.semanticId = semantic;
    return node;
}

static void stageScene(CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node, uint64_t version) {
    ctx.stagedComposableNodes = [NSMutableArray arrayWithObject:node];
    ctx.stagedComposableSceneVersion = version;
    ctx.stagedComposableDataTransferItems = [NSMutableArray array];
    ctx.stagedComposableDataTransferVersion = version;
    ctx.stagedComposableGeometryIndices = [NSMutableIndexSet indexSet];
}

static uint64_t commitTimed(CJGuiInternalSession *ctx, uint64_t token,
    CJGuiInternalComposableSceneNode *node, uint64_t version, uint64_t *prepareDelta) {
    uint64_t before = ctx.positionPrepareCount;
    stageScene(ctx, node, version);
    uint64_t started = CjguiMonotonicMicros();
    CjguiInternalRendererStatus st = CjguiCommitComposableSceneOnMain(token);
    uint64_t elapsed = CjguiMonotonicMicros() - started;
    *prepareDelta = ctx.positionPrepareCount - before;
    fprintf(stderr, "commit version=%llu status=%u micros=%llu prepareDelta=%llu rss=%llu\n",
        (unsigned long long)version, (unsigned)st, (unsigned long long)elapsed,
        (unsigned long long)*prepareDelta, (unsigned long long)residentBytes());
    return st;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr, "cost_tier no_metal\n"); return 2; }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];

        // ---- 档位声明 ----
        const NSUInteger lines = 1872;                 // 70 字节/行 ASCII
        NSString *body1 = numberedBody(lines);
        NSUInteger bytes = [body1 lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        fprintf(stderr, "TIER bytes=%lu utf16units=%lu lines=%lu font=13 nodeWidth=680 "
            "contentWidth=666 clip=680x500 targetKiB=128 actualKiB=%.2f\n",
            (unsigned long)bytes, (unsigned long)body1.length, (unsigned long)lines,
            (double)bytes / 1024.0);
        CHECK(bytes >= 120 * 1024 && bytes <= 136 * 1024, "tier_bytes_approx_128KiB");
        fprintf(stderr, "rss_baseline=%llu\n", (unsigned long long)residentBytes());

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

        // ---- V1 准备 + 完整布局 ----
        CJGuiInternalComposableSceneNode *node1 = makeNode(body1, 1, 901, @"cost-doc-A");
        uint64_t token = CjguiAllocateSession(ctx);
        uint64_t pd = 0;
        CHECK(token != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN &&
            commitTimed(ctx, token, node1, 1, &pd) == CJGUI_INTERNAL_RENDERER_OK, "v1_accepted");
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        [overlay focusNode:node1 enqueue:NO];
        [overlay positionInputProxyForNode:node1];
        NSLayoutManager *lm = overlay.inputProxy.layoutManager;
        uint64_t layoutStarted = CjguiMonotonicMicros();
        [lm ensureLayoutForTextContainer:overlay.inputProxy.textContainer];
        uint64_t fullLayoutMicros = CjguiMonotonicMicros() - layoutStarted;
        NSUInteger glyphs = lm.numberOfGlyphs;
        NSUInteger firstUnlaid = lm.firstUnlaidCharacterIndex;
        CGFloat contentHeight = [lm usedRectForTextContainer:overlay.inputProxy.textContainer].size.height;
        fprintf(stderr, "full_layout micros=%llu glyphs=%lu firstUnlaid=%lu contentHeight=%.2f rss=%llu\n",
            (unsigned long long)fullLayoutMicros, (unsigned long)glyphs,
            (unsigned long)firstUnlaid, contentHeight, (unsigned long long)residentBytes());
        CHECK(firstUnlaid == body1.length, "full_layout_reaches_end");

        // ---- 中段编辑（同长，几何不变）----
        NSString *body2 = [body1 stringByReplacingOccurrencesOfString:@"line 0900 abc"
            withString:@"line 0900 xyz"];
        CJGuiInternalComposableSceneNode *node2 = makeNode(body2, 2, 901, @"cost-doc-A");
        [overlay.activeTextLayoutTrace reset];
        CHECK(commitTimed(ctx, token, node2, 2, &pd) == CJGUI_INTERNAL_RENDERER_OK &&
            ctx.composableSceneVersion == 2, "mid_edit_settles_version2");
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        fprintf(stderr, "mid_edit_trace charEnsure=%llu/%lluus boundEnsure=%llu/%lluus "
            "firstUnlaidBefore=%llu firstUnlaidAfter=%llu posChanged=%llu rss=%llu\n",
            (unsigned long long)overlay.activeTextLayoutTrace.characterEnsureCount,
            (unsigned long long)overlay.activeTextLayoutTrace.characterEnsureMicros,
            (unsigned long long)overlay.activeTextLayoutTrace.boundingEnsureCount,
            (unsigned long long)overlay.activeTextLayoutTrace.boundingEnsureMicros,
            (unsigned long long)overlay.activeTextLayoutTrace.firstUnlaidBefore,
            (unsigned long long)overlay.activeTextLayoutTrace.firstUnlaidAfter,
            (unsigned long long)overlay.activeTextLayoutTrace.positionChangedWrites,
            (unsigned long long)residentBytes());

        // ---- 滚动采样 + 逐帧布局问题 ----
        CJGuiInternalComposableSceneNode *active = ctx.composableNodes.firstObject;
        CGFloat maxScroll = MAX(0.0, contentHeight - 488.0);
        CGFloat offsets[] = { 0.0, 400.0, 2000.0, 8000.0, 16000.0, maxScroll };
        BOOL allNonBlank = YES;
        for (NSUInteger i = 0; i < 6; i++) {
            [overlay setMultilineScrollOffset:offsets[i] forNode:active];
            uint64_t firstMicros = 0, repeatMicros = 0;
            NSUInteger firstGlyphs = 0, repeatGlyphs = 0;
            uint64_t firstBoundEnsure = 0, repeatBoundEnsure = 0, repeatFirstUnlaid = 0;
            for (NSUInteger rep = 0; rep < 3; rep++) {
                [overlay.activeTextLayoutTrace reset];
                uint64_t lmicros = 0, dmicros = 0, smicros = 0, cmicros = 0, rmicros = 0;
                NSUInteger g = 0;
                [overlay drawMultilineNode:active active:YES sourceLayout:nil
                    outLayoutMicros:&lmicros outDrawMicros:&dmicros outSaveMicros:&smicros
                    outClipMicros:&cmicros outRestoreMicros:&rmicros outGlyphs:&g];
                if (rep == 0) {
                    firstMicros = lmicros; firstGlyphs = g;
                    firstBoundEnsure = overlay.activeTextLayoutTrace.boundingEnsureCount;
                } else {
                    repeatMicros += lmicros; repeatGlyphs = g;
                    repeatBoundEnsure += overlay.activeTextLayoutTrace.boundingEnsureCount;
                    repeatFirstUnlaid = overlay.activeTextLayoutTrace.firstUnlaidBefore;
                }
                if (g == 0) allNonBlank = NO;
            }
            fprintf(stderr, "scroll offset=%.0f firstLayoutUs=%llu firstGlyphs=%lu firstBoundEnsure=%llu "
                "repeat2LayoutUs=%llu repeatGlyphs=%lu repeatBoundEnsure=%llu repeatFirstUnlaid=%llu\n",
                offsets[i], (unsigned long long)firstMicros, (unsigned long)firstGlyphs,
                (unsigned long long)firstBoundEnsure, (unsigned long long)repeatMicros,
                (unsigned long)repeatGlyphs, (unsigned long long)repeatBoundEnsure,
                (unsigned long long)repeatFirstUnlaid);
        }
        CHECK(allNonBlank, "scroll_samples_picture_nonblank");
        fprintf(stderr, "rss_after_scroll=%llu\n", (unsigned long long)residentBytes());

        // ---- 切换/返回 ----
        uint64_t buildBefore = overlay.multilineLayoutBuildCount;
        uint64_t fullBefore = overlay.multilineLayoutFullLayoutCount;
        CJGuiInternalComposableSceneNode *nodeB = makeNode(numberedBody(240), 3, 950, @"cost-doc-B");
        commitTimed(ctx, token, nodeB, 3, &pd);
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        [overlay focusNode:nodeB enqueue:NO];
        [overlay positionInputProxyForNode:nodeB];
        uint64_t swMicros = 0; NSUInteger swGlyphs = 0;
        [overlay drawMultilineNode:nodeB active:YES sourceLayout:nil outLayoutMicros:&swMicros
            outDrawMicros:NULL outSaveMicros:NULL outClipMicros:NULL outRestoreMicros:NULL outGlyphs:&swGlyphs];
        CJGuiInternalComposableSceneNode *nodeA2 = makeNode(body2, 4, 901, @"cost-doc-A");
        commitTimed(ctx, token, nodeA2, 4, &pd);
        [overlay setNodesFromProjection:ctx.view.composableNodes];
        [overlay focusNode:nodeA2 enqueue:NO];
        [overlay positionInputProxyForNode:nodeA2];
        uint64_t retMicros = 0; NSUInteger retGlyphs = 0;
        [overlay drawMultilineNode:nodeA2 active:YES sourceLayout:nil outLayoutMicros:&retMicros
            outDrawMicros:NULL outSaveMicros:NULL outClipMicros:NULL outRestoreMicros:NULL outGlyphs:&retGlyphs];
        fprintf(stderr, "switch_return switchUs=%llu switchGlyphs=%lu returnUs=%llu returnGlyphs=%lu "
            "layoutBuildDelta=%llu fullLayoutDelta=%llu cacheCount=%lu highWater=%u rss=%llu\n",
            (unsigned long long)swMicros, (unsigned long)swGlyphs,
            (unsigned long long)retMicros, (unsigned long)retGlyphs,
            (unsigned long long)(overlay.multilineLayoutBuildCount - buildBefore),
            (unsigned long long)(overlay.multilineLayoutFullLayoutCount - fullBefore),
            (unsigned long)overlay.multilineLayoutCache.count,
            (unsigned)overlay.multilineLayoutCacheHighWater, (unsigned long long)residentBytes());
        CHECK(swGlyphs > 0 && retGlyphs > 0, "switch_return_picture_nonblank");

        // ---- 缓存有界探针：20 个不同身份（短文，独立声明）----
        fprintf(stderr, "CACHE_PROBE bodies=20 lines=40 distinctSemantics cap=16\n");
        for (NSUInteger i = 0; i < 20; i++) {
            NSString *sem = [NSString stringWithFormat:@"cost-probe-%lu", (unsigned long)i];
            CJGuiInternalComposableSceneNode *n = makeNode(numberedBody(40), 10 + i, 1000 + i, sem);
            commitTimed(ctx, token, n, 10 + i, &pd);
            [overlay setNodesFromProjection:ctx.view.composableNodes];
            [overlay focusNode:n enqueue:NO];
            [overlay positionInputProxyForNode:n];
            uint64_t m = 0; NSUInteger g = 0;
            [overlay drawMultilineNode:n active:NO sourceLayout:nil outLayoutMicros:&m
                outDrawMicros:NULL outSaveMicros:NULL outClipMicros:NULL outRestoreMicros:NULL outGlyphs:&g];
        }
        fprintf(stderr, "cache_bounded count=%lu order=%lu highWater=%u offsets=%lu buildCount=%llu "
            "fullLayoutCount=%llu rss=%llu\n",
            (unsigned long)overlay.multilineLayoutCache.count,
            (unsigned long)overlay.multilineLayoutCacheOrder.count,
            (unsigned)overlay.multilineLayoutCacheHighWater,
            (unsigned long)overlay.multilineScrollOffsets.count,
            (unsigned long long)overlay.multilineLayoutBuildCount,
            (unsigned long long)overlay.multilineLayoutFullLayoutCount,
            (unsigned long long)residentBytes());
        CHECK(overlay.multilineLayoutCache.count <= 16 && overlay.multilineLayoutCacheHighWater <= 16,
            "layout_cache_bounded_16");
        CHECK(overlay.multilineScrollOffsets.count <= 128 + overlay.nodes.count,
            "reading_offsets_bounded");

        // ---- 一次短静置 ----
        [overlay.activeTextLayoutTrace reset];
        uint64_t idleCharBefore = overlay.activeTextLayoutTrace.characterEnsureCount;
        uint64_t idleBoundBefore = overlay.activeTextLayoutTrace.boundingEnsureCount;
        uint64_t idleRssBefore = residentBytes();
        usleep(200000); // 200ms 短静置
        uint64_t idleCharAfter = overlay.activeTextLayoutTrace.characterEnsureCount;
        uint64_t idleBoundAfter = overlay.activeTextLayoutTrace.boundingEnsureCount;
        fprintf(stderr, "idle_200ms charEnsure=%llu->%llu boundEnsure=%llu->%llu rss=%llu->%llu\n",
            (unsigned long long)idleCharBefore, (unsigned long long)idleCharAfter,
            (unsigned long long)idleBoundBefore, (unsigned long long)idleBoundAfter,
            (unsigned long long)idleRssBefore, (unsigned long long)residentBytes());
        CHECK(idleCharAfter == idleCharBefore && idleBoundAfter == idleBoundBefore,
            "idle_no_layout_work");

        CjguiReleaseSession(token);
        [window setContentView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 680, 500)]];
        fprintf(stderr, "cost_tier failures=%d\n", failures);
        return failures ? 1 : 0;
    }
}