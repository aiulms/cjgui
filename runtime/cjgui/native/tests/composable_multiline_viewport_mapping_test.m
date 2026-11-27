// 通用阅读视口的两个原生契约（issue 04745be1）：
// 1) 查询光标矩形（AppKit firstRect / AX）只做只读投影：不得改写多行阅读滚动。
//    显式聚焦、选区、输入与 locate 路径仍各自 reveal。
// 2) 静态密封绘制与活动输入布局共享同一行几何：可编辑多行的密封布局禁用
//    非连续布局，避免中段滚动按估算行原点映射到另一字符；脱离输入的只读
//    绘制保留历史标志。
//
// 用无窗口显示的真实 session/overlay 路径断言。RED 对照：CJGUI_HEAD_REFERENCE
// 编译同一测试并链接修复前 native（滚动键与密封标志尚不存在）。
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, n) do { BOOL ok = (c); \
    fprintf(stderr, "viewport_mapping case=%s result=%s\n", n, ok ? "PASS" : "FAIL"); \
    if (!ok) failures++; } while (0)

static NSString *numberedBody(NSUInteger lines) {
    NSMutableString *body = [NSMutableString stringWithCapacity:lines * 64];
    for (NSUInteger i = 0; i < lines; i++) {
        [body appendFormat:@"line %04lu abcdefghijklmnopqrstuvwxyz0123456789 ABCDEFGHIJKLMNOPQRSTUV\n",
            (unsigned long)i];
    }
    return body;
}

// 行宽为 70 个 UTF-16 单元；按真实行标签定位起点，不用估算的每行字符数。
static NSUInteger lineStart(NSString *body, NSUInteger line) {
    NSString *tag = [NSString stringWithFormat:@"line %04lu ", (unsigned long)line];
    NSRange r = [body rangeOfString:tag];
    return r.location == NSNotFound ? NSNotFound : r.location;
}

static CJGuiInternalComposableSceneNode *makeMultilineNode(NSString *body) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    CjguiInternalRendererComposableNode raw = {0};
    raw.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    raw.nodeId = 901; raw.resourceId = 11; raw.projectionVersion = 1;
    raw.x = 0; raw.y = 0; raw.width = 680; raw.height = 5200;
    raw.clipX = 0; raw.clipY = 0; raw.clipWidth = 680; raw.clipHeight = 500;
    raw.fontSize = 13; raw.textAlpha = 1; raw.isInteractive = 1;
    node.node = raw; node.index = 0; node.value = body;
    node.styleRunsSignature = @""; node.textTextureCacheKey = @"";
    node.semanticId = @"viewport-mapping-doc";
    return node;
}

static void queryScrollChecks(id<MTLDevice> device) {
    NSString *body = numberedBody(240);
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
    CJGuiInternalComposableSceneNode *node = makeMultilineNode(body);
    ctx.stagedComposableNodes = [NSMutableArray arrayWithObject:node];
    ctx.stagedComposableSceneVersion = 1;
    ctx.stagedComposableDataTransferItems = [NSMutableArray array];
    ctx.stagedComposableDataTransferVersion = 1;
    uint64_t token = CjguiAllocateSession(ctx);
    CHECK(token != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN &&
        CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK,
        "scene_accepted");
    [overlay setNodesFromProjection:ctx.view.composableNodes];
    [overlay focusNode:node enqueue:NO];
    CHECK([overlay activeFocusableNode] == node, "reading_node_focused");

    const CGFloat readingScroll = 400.0;
    [overlay setMultilineScrollOffset:readingScroll forNode:node];

    NSRange actual = NSMakeRange(NSNotFound, 0);
    BOOL answered = NO;
    NSRect head = [overlay candidateRectForCharacterRange:NSMakeRange(0, 0)
        actualRange:&actual answered:&answered];
    CGFloat afterHead = [overlay multilineScrollOffsetForNode:node];
    fprintf(stderr, "query_head answered=%d actual=%lu,%lu rect=%.2f,%.2f,%.2f,%.2f "
        "scroll_before=%.2f scroll_after=%.2f\n",
        (int)answered, (unsigned long)actual.location, (unsigned long)actual.length,
        NSMinX(head), NSMinY(head), NSWidth(head), NSHeight(head),
        readingScroll, afterHead);
    CHECK(answered && !NSIsEmptyRect(head) && fabs(afterHead - readingScroll) < 0.001,
        "query_at_document_head_does_not_scroll");

    [overlay setMultilineScrollOffset:readingScroll forNode:node];
    NSUInteger midCharacter = lineStart(body, 120);
    CHECK(midCharacter != NSNotFound, "mid_line_identity_located");
    NSRect mid = [overlay candidateRectForCharacterRange:NSMakeRange(midCharacter, 0)
        actualRange:NULL answered:&answered];
    CGFloat afterMid = [overlay multilineScrollOffsetForNode:node];
    fprintf(stderr, "query_mid answered=%d rect=%.2f,%.2f,%.2f,%.2f scroll_before=%.2f "
        "scroll_after=%.2f\n", (int)answered, NSMinX(mid), NSMinY(mid), NSWidth(mid),
        NSHeight(mid), readingScroll, afterMid);
    CHECK(answered && !NSIsEmptyRect(mid) && fabs(afterMid - readingScroll) < 0.001,
        "query_mid_body_does_not_scroll");

    // 查询矩形仍必须落在保留视口内：与 TextKit 整段布局的该行几何一致。
    [overlay setMultilineScrollOffset:readingScroll forNode:node];
    NSUInteger probeCharacter = lineStart(body, 30);
    CHECK(probeCharacter != NSNotFound, "probe_line_identity_located");
    NSLayoutManager *layoutManager = overlay.inputProxy.layoutManager;
    [overlay positionInputProxyForNode:node];
    [layoutManager ensureLayoutForTextContainer:overlay.inputProxy.textContainer];
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:probeCharacter];
    NSRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
    NSRect content = NSInsetRect(CjguiComposableRect(node, overlay), 7.0, 6.0);
    CGFloat expectedX = NSMinX(content) +
        [layoutManager locationForGlyphAtIndex:glyph].x;
    CGFloat expectedY = NSMinY(content) + NSMinY(line) - readingScroll;
    NSRect probe = [overlay candidateRectForCharacterRange:NSMakeRange(probeCharacter, 0)
        actualRange:NULL answered:&answered];
    fprintf(stderr, "query_mapping expected=%.2f,%.2f,%.2f actual=%.2f,%.2f,%.2f line=%.2f,%.2f\n",
        expectedX, expectedY, MAX(1.0, NSHeight(line)), NSMinX(probe), NSMinY(probe),
        NSHeight(probe), NSMinY(line), NSHeight(line));
    CHECK(answered && fabs(NSMinX(probe) - expectedX) < 0.51 &&
        fabs(NSMinY(probe) - expectedY) < 0.51 &&
        fabs(NSHeight(probe) - MAX(1.0, NSHeight(line))) < 0.51,
        "query_rect_matches_laid_out_line_in_retained_viewport");

    // 显式 reveal 路径仍须移动视口，修复不能以取消 reveal 换取通过。
    [overlay.inputProxy setSelectedRange:NSMakeRange(0, 0)];
    [overlay revealActiveMultilineCaret:node];
    CGFloat afterReveal = [overlay multilineScrollOffsetForNode:node];
    fprintf(stderr, "explicit_reveal scroll_after=%.2f\n", afterReveal);
    CHECK(fabs(afterReveal) < 0.001, "explicit_caret_reveal_still_scrolls_to_caret");

    CjguiReleaseSession(token);
    [window setContentView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 680, 500)]];
}

static void sealedLayoutChecks(id<MTLDevice> device) {
    NSString *body = numberedBody(240);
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
    CJGuiInternalComposableSceneNode *node = makeMultilineNode(body);
    ctx.stagedComposableNodes = [NSMutableArray arrayWithObject:node];
    ctx.stagedComposableSceneVersion = 1;
    ctx.stagedComposableDataTransferItems = [NSMutableArray array];
    ctx.stagedComposableDataTransferVersion = 1;
    uint64_t token = CjguiAllocateSession(ctx);
    CHECK(token != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN &&
        CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK,
        "sealed_scene_accepted");
    [overlay setNodesFromProjection:ctx.view.composableNodes];
    [overlay focusNode:node enqueue:NO];
    [overlay positionInputProxyForNode:node];

    NSArray *tiles = @[ [NSValue valueWithRect:NSMakeRect(0, 0, 680, 500)] ];
    NSRect coverage = NSMakeRect(0, 0, 680, 5200);
    CjguiTextRasterSourceCredential *inputCredential = CjguiCreateTextRasterSourceCredential(
        node, overlay.inputProxy.textStorage, overlay.inputProxy.layoutManager,
        overlay.inputProxy.textContainer, overlay.inputProxy, body, 1.0, coverage, tiles,
        NSZeroPoint, 400.0, 0, 0);
    CHECK(inputCredential != nil, "editable_input_credential_created");
    if (inputCredential) {
        CHECK([inputCredential.layoutDescription[@"sealed_contiguous_input"] boolValue],
            "editable_input_description_declares_contiguous_seal");
        CjguiPreparedTextNodeLayout *sealed = CjguiCreateSealedRasterLayout(inputCredential);
        CHECK(sealed != nil && !sealed.layoutManager.allowsNonContiguousLayout,
            "editable_input_seal_layout_is_contiguous");
        if (sealed) {
            // 中段滚动映射：先只布局近处行，再询问远处行。密封画面必须直接给出
            // 精确行原点；非连续布局会先返回估算值 (HEAD 实测 2802 vs 精确 2912)，
            // 绘制把整段画面映射到另一批字符上。
            NSUInteger nearStart = lineStart(body, 30);
            NSUInteger farStart = lineStart(body, 200);
            CHECK(nearStart != NSNotFound && farStart != NSNotFound, "seal_line_identities_located");
            [sealed.layoutManager ensureLayoutForCharacterRange:NSMakeRange(nearStart, 1)];
            NSRect earlyLine = [sealed.layoutManager lineFragmentRectForGlyphAtIndex:
                [sealed.layoutManager glyphIndexForCharacterAtIndex:farStart] effectiveRange:NULL];
            [sealed.layoutManager ensureLayoutForTextContainer:sealed.container];
            NSRect settledLine = [sealed.layoutManager lineFragmentRectForGlyphAtIndex:
                [sealed.layoutManager glyphIndexForCharacterAtIndex:farStart] effectiveRange:NULL];
            fprintf(stderr, "seal_mid_scroll early=%.2f,%.2f settled=%.2f,%.2f delta=%.2f\n",
                NSMinY(earlyLine), NSHeight(earlyLine), NSMinY(settledLine),
                NSHeight(settledLine), NSMinY(earlyLine) - NSMinY(settledLine));
            CHECK(fabs(NSMinY(earlyLine) - NSMinY(settledLine)) < 0.51,
                "sealed_mid_body_scroll_maps_to_exact_line");
            NSLayoutManager *live = overlay.inputProxy.layoutManager;
            [live ensureLayoutForTextContainer:overlay.inputProxy.textContainer];
            [sealed.layoutManager ensureLayoutForTextContainer:sealed.container];
            NSUInteger probes[] = { nearStart, farStart };
            for (NSUInteger i = 0; i < 2; i++) {
                NSUInteger character = probes[i];
                NSUInteger liveGlyph = [live glyphIndexForCharacterAtIndex:character];
                NSUInteger sealedGlyph = [sealed.layoutManager glyphIndexForCharacterAtIndex:character];
                NSRect liveLine = [live lineFragmentRectForGlyphAtIndex:liveGlyph effectiveRange:NULL];
                NSRect sealedLine = [sealed.layoutManager lineFragmentRectForGlyphAtIndex:sealedGlyph
                    effectiveRange:NULL];
                fprintf(stderr, "seal_line_parity character=%lu live=%.2f,%.2f sealed=%.2f,%.2f\n",
                    (unsigned long)character, NSMinY(liveLine), NSHeight(liveLine),
                    NSMinY(sealedLine), NSHeight(sealedLine));
                char label[96];
                snprintf(label, sizeof(label), "sealed_line_geometry_matches_live_layout_%lu",
                    (unsigned long)character);
                CHECK(fabs(NSMinY(liveLine) - NSMinY(sealedLine)) < 0.51 &&
                    fabs(NSHeight(liveLine) - NSHeight(sealedLine)) < 0.51, label);
            }
        }
    }

    // 脱离输入的只读画家保留历史非连续标志：修复只约束可编辑输入。
    NSTextStorage *coldStorage = [[NSTextStorage alloc] initWithString:body
        attributes:@{ NSFontAttributeName: CjguiComposableFont(node),
                      NSForegroundColorAttributeName: [NSColor blackColor] }];
    NSLayoutManager *coldManager = [NSLayoutManager new];
    coldManager.allowsNonContiguousLayout = YES;
    [coldStorage addLayoutManager:coldManager];
    NSTextContainer *coldContainer = [[NSTextContainer alloc] initWithSize:NSMakeSize(666.0, CGFLOAT_MAX)];
    [coldManager addTextContainer:coldContainer];
    CjguiTextRasterSourceCredential *detachedCredential = CjguiCreateTextRasterSourceCredential(
        node, coldStorage, coldManager, coldContainer, nil, body, 1.0, coverage, tiles,
        NSZeroPoint, 400.0, 0, 0);
    CHECK(detachedCredential != nil, "detached_readonly_credential_created");
    if (detachedCredential) {
        CHECK(![detachedCredential.layoutDescription[@"sealed_contiguous_input"] boolValue],
            "detached_readonly_description_keeps_historical_flag");
        CjguiPreparedTextNodeLayout *detachedSealed = CjguiCreateSealedRasterLayout(detachedCredential);
        CHECK(detachedSealed != nil && detachedSealed.layoutManager.allowsNonContiguousLayout,
            "detached_readonly_seal_keeps_noncontiguous_layout");
    }

#ifndef CJGUI_HEAD_REFERENCE
    // 静态纹理键必须区分阅读滚动，否则返回再进入会复用文档头部画面。
    NSString *plainKey = CjguiComposableTextTextureKey(node, 1.0, 1.0, body,
        NSMakeRect(0, 0, 680, 500));
    node.multilineTextureScroll = 400.0;
    NSString *scrolledKey = CjguiComposableTextTextureKey(node, 1.0, 1.0, body,
        NSMakeRect(0, 0, 680, 500));
    node.multilineTextureScroll = 0.0;
    fprintf(stderr, "texture_key plain_len=%lu scrolled_len=%lu\n",
        (unsigned long)plainKey.length, (unsigned long)scrolledKey.length);
    CHECK(![plainKey isEqualToString:scrolledKey] && [scrolledKey containsString:@":mlscroll:"],
        "texture_key_separates_reading_scroll");
#else
    fprintf(stderr, "viewport_mapping case=texture_key_separates_reading_scroll result=SKIP_HEAD\n");
#endif

    CjguiReleaseSession(token);
    [window setContentView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 680, 500)]];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr, "viewport_mapping no_metal\n"); return 2; }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        queryScrollChecks(device);
        sealedLayoutChecks(device);
        fprintf(stderr, "viewport_mapping failures=%d\n", failures);
        return failures ? 1 : 0;
    }
}
