#import "cjgui_macos_textkit_layout.h"
#import "cjgui_composable_font_snapshot.h"

@interface CjguiPreparedTextNodeLayout ()
@property(nonatomic, strong) NSTextStorage *storage;
@property(nonatomic, strong) NSLayoutManager *layoutManager;
@property(nonatomic, strong) NSTextContainer *container;
@property(nonatomic, assign) NSRect textRect;
@property(nonatomic, assign) CjguiReadonlyTextPaintFacts readonlyTextPaintFacts;
// Content alignment is part of the layout identity: the same text/size with a
// different horizontal or vertical alignment is a different immutable layout.
@property(nonatomic, assign) int64_t contentAlignX;
@property(nonatomic, assign) int64_t contentAlignY;
// TextKit does not supply a truncation token when the last visible paragraph
// ends in a hard break. Shape that entire terminal paint line together, so
// contextual fallback, kerning and fractional glyph positions remain coherent.
// The original storage remains the full source; this is only a paint layout.
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *terminalEllipsis;
@property(nonatomic, assign) NSPoint terminalEllipsisOrigin;
@property(nonatomic, assign) NSRange overflowPaintGlyphs;
@property(nonatomic, assign) NSRange terminalSourceCharacters;
// Geometry is immutable after publication. A paint-only candidate may borrow it,
// with scoped temporary colours restored before returning to the owner.
@property(nonatomic, copy) NSString *metricSignature;
@property(nonatomic, copy) NSAttributedString *paintOverlay;
// Captured at prepare time because an empty value has no glyph to measure, and
// asking the storage for the attribute at index 0 throws on zero length.
@property(nonatomic, assign) CGFloat defaultLineHeight;
@property(nonatomic, assign) CGFloat sourceScroll;
// The lease follows the retained layout, not the scene or a borrowed pointer.
@property(nonatomic, assign) uint64_t positionLease;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, CjguiPositionLine *> *positionLines;
@property(nonatomic, weak) CJGuiInternalSession *diagnosticSession;
- (CjguiPositionLine *)positionLineForKey:(NSNumber *)key;
- (void)reservePositionLineSlot;
- (void)rememberPositionLine:(CjguiPositionLine *)line forKey:(NSNumber *)key;
@end
@implementation CjguiPreparedTextNodeLayout
- (CjguiPositionLine *)positionLineForKey:(NSNumber *)key {
    return self.positionLines[key];
}

- (void)reservePositionLineSlot {
    if (self.positionLines.count >= 32) [self.positionLines removeAllObjects];
}

- (void)rememberPositionLine:(CjguiPositionLine *)line forKey:(NSNumber *)key {
    self.positionLines[key] = line;
}
@end

static uint64_t gCjguiNextPreparedTextPositionLease = 0;

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiNextPreparedTextPositionLease(void) {
    return ++gCjguiNextPreparedTextPositionLease;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextLayoutBindPosition(CjguiPreparedTextNodeLayout *layout,
    CJGuiInternalSession *diagnosticSession) {
    layout.positionLease = CjguiNextPreparedTextPositionLease();
    layout.diagnosticSession = diagnosticSession;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextLayoutRecordMetricSignature(CjguiPreparedTextNodeLayout *layout, NSString *signature) {
    layout.metricSignature = signature;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutWrapExisting(
    NSTextStorage *storage, NSLayoutManager *manager, NSTextContainer *container, NSRect textRect) {
    CjguiPreparedTextNodeLayout *layout = [CjguiPreparedTextNodeLayout new];
    layout.storage = storage;
    layout.layoutManager = manager;
    layout.container = container;
    layout.textRect = textRect;
    return layout;
}

CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiReadonlyTextLineLimit(CjguiInternalRendererComposableNode raw) {
    if (raw.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        raw.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON) return 0;
    return raw.textMaxLines ?: (raw.textOverflow == 1 ? 1 : 0);
}

CJGUI_MACOS_NATIVE_PRIVATE id CjguiFreezeRasterAttributeValue(id value, NSUInteger depth) {
    if (!value || depth > 24) return nil;
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class] ||
        [value isKindOfClass:NSData.class] || [value isKindOfClass:NSNull.class] ||
        [value isKindOfClass:NSFont.class] || [value isKindOfClass:NSColor.class] ||
        [value isKindOfClass:NSParagraphStyle.class] || [value isKindOfClass:NSValue.class])
        return [value copy];
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *items = [NSMutableArray arrayWithCapacity:[value count]];
        for (id item in value) {
            id frozen = CjguiFreezeRasterAttributeValue(item, depth + 1);
            if (!frozen) return nil;
            [items addObject:frozen];
        }
        return [items copy];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *items = [NSMutableDictionary dictionaryWithCapacity:[value count]];
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) return nil;
            id frozenKey = [key copy];
            id frozenValue = CjguiFreezeRasterAttributeValue(value[key], depth + 1);
            if (!frozenValue) return nil;
            items[frozenKey] = frozenValue;
        }
        return [items copy];
    }
    // Custom attachments, delegates, mutable drawing objects and unknown
    // platform values have no closed immutable-copy contract here.
    return nil;
}

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSDictionary *> *CjguiFreezeRasterAttributeRuns(
    NSTextStorage *storage, NSAttributedString **outAttributedBody) {
    if (outAttributedBody) *outAttributedBody = nil;
    if (!storage) return nil;
    NSString *body = [storage.string copy] ?: @"";
    NSMutableArray<NSDictionary *> *runs = [NSMutableArray array];
    NSMutableAttributedString *frozenBody = [[NSMutableAttributedString alloc] initWithString:body];
    // Repeated fallback runs often carry the same attribute dictionary. Share
    // its deep copy within this synchronous capture only. The next capture
    // must still observe changes made to the same live object in TextKit.
    NSMapTable<NSDictionary *, NSDictionary *> *frozenDictionaries =
        [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
            valueOptions:NSPointerFunctionsStrongMemory capacity:0];
    NSUInteger cursor = 0;
    while (cursor < body.length) {
        NSRange range = NSMakeRange(0, 0);
        NSDictionary *attributes = [storage attributesAtIndex:cursor effectiveRange:&range] ?: @{};
        range = NSIntersectionRange(range, NSMakeRange(0, body.length));
        if (range.location != cursor || range.length == 0)
            return nil;
        NSDictionary *frozenValue = [frozenDictionaries objectForKey:attributes];
        if (!frozenValue) {
            frozenValue = CjguiFreezeRasterAttributeValue(attributes, 0);
            if (![frozenValue isKindOfClass:NSDictionary.class]) return nil;
            if (frozenDictionaries.count < 64)
                [frozenDictionaries setObject:frozenValue forKey:attributes];
        }
        NSDictionary *run = @{ @"range": [NSValue valueWithRange:range], @"attributes": frozenValue };
        [runs addObject:run];
        [frozenBody setAttributes:frozenValue range:range];
        cursor = NSMaxRange(range);
    }
    if (outAttributedBody) *outAttributedBody = [frozenBody copy];
    return [runs copy];
}

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSDictionary *> *CjguiFreezeTemporaryAttributeRuns(
    NSLayoutManager *layoutManager, NSUInteger length) {
    if (!layoutManager) return nil;
    NSMutableArray<NSDictionary *> *runs = [NSMutableArray array];
    NSUInteger cursor = 0;
    while (cursor < length) {
        NSRange range = NSMakeRange(0, 0);
        NSDictionary *attributes = [layoutManager temporaryAttributesAtCharacterIndex:cursor
            effectiveRange:&range];
        range = NSIntersectionRange(range, NSMakeRange(0, length));
        id frozenValue = CjguiFreezeRasterAttributeValue(attributes ?: @{}, 0);
        if (![frozenValue isKindOfClass:NSDictionary.class] || range.location != cursor || range.length == 0)
            return nil;
        [runs addObject:@{@"range": [NSValue valueWithRange:range], @"attributes": frozenValue}];
        cursor = NSMaxRange(range);
    }
    return [runs copy];
}

// Only bounded read-only labels call this. The paragraph/glyph layout stays
// the geometry owner; a suffix is needed solely for TextKit's hard-break case.
static void CjguiPrepareTerminalEllipsis(CjguiPreparedTextNodeLayout *p) {
    NSLayoutManager *lm = p.layoutManager;
    NSRange visible = [lm glyphRangeForTextContainer:p.container];
    if (!visible.length) return;
    __block NSRange last = NSMakeRange(NSNotFound,0);
    __block NSRect lineRect = NSZeroRect;
    __block NSUInteger lineCount = 0;
    [lm enumerateLineFragmentsForGlyphRange:visible usingBlock:^(NSRect rect, NSRect used,
        NSTextContainer *container, NSRange glyphs, BOOL *stop) {
        last = glyphs;
        lineRect = rect;
        lineCount++;
    }];
    if (last.location == NSNotFound) return;
    BOOL ellipsized = [lm truncatedGlyphRangeInLineFragmentForGlyphAtIndex:last.location].location != NSNotFound;
    p.readonlyTextPaintFacts = (CjguiReadonlyTextPaintFacts){p.textRect, lineCount, ellipsized};
    if (ellipsized) return;
    NSRange chars = [lm characterRangeForGlyphRange:last actualGlyphRange:NULL];
    NSString *body = p.storage.string;
    if (NSMaxRange(chars) >= body.length) return;
    NSUInteger end = NSMaxRange(chars);
    while (end > chars.location) {
        unichar c = [body characterAtIndex:end-1];
        if (c!='\n' && c!='\r' && c!=0x2028 && c!=0x2029) break;
        end--;
    }
    NSMutableDictionary *attrs = [[p.storage attributesAtIndex:
        end > chars.location ? end-1 : chars.location effectiveRange:NULL] mutableCopy];
    // Font fallback mutates NSTextStorage's NSFont attributes during layout.
    // A punctuation token must start with the declared font, not inherit the
    // CJK/emoji fallback font chosen for the preceding source glyph.
    NSFont *declaredFont = attrs[CjguiDeclaredPaintFontAttribute];
    if (declaredFont) attrs[NSFontAttributeName] = declaredFont;
    CjguiPreparedTextNodeLayout *suffix = [CjguiPreparedTextNodeLayout new];
    NSMutableAttributedString *paintLine = [[p.storage attributedSubstringFromRange:
        NSMakeRange(chars.location,end-chars.location)] mutableCopy];
    [paintLine enumerateAttribute:CjguiDeclaredPaintFontAttribute inRange:NSMakeRange(0,paintLine.length)
        options:0 usingBlock:^(id font, NSRange range, BOOL *stop) {
            if (font) [paintLine addAttribute:NSFontAttributeName value:font range:range];
        }];
    [paintLine appendAttributedString:[[NSAttributedString alloc] initWithString:@"…" attributes:attrs]];
    suffix.storage = [[NSTextStorage alloc] initWithAttributedString:paintLine];
    suffix.layoutManager = [NSLayoutManager new];
    [suffix.storage addLayoutManager:suffix.layoutManager];
    suffix.container = [[NSTextContainer alloc] initWithSize:NSMakeSize(NSWidth(lineRect),CGFLOAT_MAX/4.0)];
    suffix.container.lineFragmentPadding = 0;
    suffix.container.maximumNumberOfLines = 1;
    suffix.container.lineBreakMode = NSLineBreakByTruncatingTail;
    [suffix.layoutManager addTextContainer:suffix.container];
    [suffix.layoutManager ensureLayoutForTextContainer:suffix.container];
    p.overflowPaintGlyphs = NSMakeRange(visible.location,last.location-visible.location);
    p.terminalEllipsisOrigin = NSMakePoint(NSMinX(lineRect), NSMinY(lineRect)+[lm locationForGlyphAtIndex:last.location].y
        -[suffix.layoutManager locationForGlyphAtIndex:0].y);
    p.terminalSourceCharacters = NSMakeRange(chars.location,end-chars.location);
    p.terminalEllipsis = suffix;
    p.readonlyTextPaintFacts = (CjguiReadonlyTextPaintFacts){p.textRect, lineCount, YES};
}

static void CjguiSetPaintOverlay(CjguiPreparedTextNodeLayout *p) {
    if (!p.paintOverlay || !p.storage.length) return;
    NSRange whole=NSMakeRange(0,p.storage.length);
    [p.layoutManager addTemporaryAttribute:NSBackgroundColorAttributeName value:NSColor.clearColor forCharacterRange:whole];
    [p.paintOverlay enumerateAttributesInRange:whole options:0 usingBlock:^(NSDictionary *attrs,NSRange range,BOOL *stop){
        NSColor *foreground=attrs[NSForegroundColorAttributeName];
        if(foreground)[p.layoutManager addTemporaryAttribute:NSForegroundColorAttributeName value:foreground forCharacterRange:range];
        NSColor *background=attrs[NSBackgroundColorAttributeName];
        if(background)[p.layoutManager addTemporaryAttribute:NSBackgroundColorAttributeName value:background forCharacterRange:range];
    }];
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiDrawPreparedGlyphs(CjguiPreparedTextNodeLayout *p, NSRange glyphs, NSPoint origin) {
    NSArray *saved=p.paintOverlay ? CjguiFreezeTemporaryAttributeRuns(p.layoutManager,p.storage.length) : nil;
    @try {
        CjguiSetPaintOverlay(p);
        if (p.terminalEllipsis) glyphs = NSIntersectionRange(glyphs,p.overflowPaintGlyphs);
        [p.layoutManager drawBackgroundForGlyphRange:glyphs atPoint:origin];
        [p.layoutManager drawGlyphsForGlyphRange:glyphs atPoint:origin];
        if (p.terminalEllipsis) {
            NSPoint point = NSMakePoint(origin.x+p.terminalEllipsisOrigin.x,origin.y+p.terminalEllipsisOrigin.y);
            NSRange suffixGlyphs = [p.terminalEllipsis.layoutManager glyphRangeForTextContainer:p.terminalEllipsis.container];
            CjguiDrawPreparedGlyphs(p.terminalEllipsis,suffixGlyphs,point);
        }
    } @finally {
        if(p.paintOverlay){
            NSRange whole=NSMakeRange(0,p.storage.length);
            [p.layoutManager removeTemporaryAttribute:NSForegroundColorAttributeName forCharacterRange:whole];
            [p.layoutManager removeTemporaryAttribute:NSBackgroundColorAttributeName forCharacterRange:whole];
            for(NSDictionary *run in saved)[p.layoutManager addTemporaryAttributes:run[@"attributes"] forCharacterRange:[run[@"range"] rangeValue]];
        }
    }
}

#ifdef CJGUI_INTERNAL_TESTING
static uint64_t CjguiTestAttributedGeometryBuilds=0;
#endif

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateForNode(
    CjguiInternalRendererComposableNode node, NSRect textRect, NSAttributedString *frozenText,
    NSFont *baseFont, CJGuiInternalSession *diagnosticSession, uint64_t positionLease,
    NS_NOESCAPE void (^geometryBuilt)(void)) {
#ifdef CJGUI_INTERNAL_TESTING
    CjguiTestAttributedGeometryBuilds++;
#endif
    if (NSIsEmptyRect(textRect) || textRect.size.width <= 0 || textRect.size.height <= 0) return nil;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:frozenText];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    [storage addLayoutManager:layoutManager];
    NSSize containerSize = textRect.size;
    // The focused multiline proxy lays out the whole paragraph in a finite
    // width and unbounded height. Keep the inactive shared layout on that
    // same vertical geometry; the node's textRect and tiles still bound what
    // can paint or contribute accepted pixels.
    if (node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        containerSize.height = CGFLOAT_MAX;
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:containerSize];
    container.widthTracksTextView = NO;
    // drawWithRect uses the complete inset rectangle for line breaking. The
    // default TextKit padding would narrow that width by 10pt and move glyphs
    // whenever the same node crosses the single/multiple tile boundary.
    container.lineFragmentPadding = 0.0;
    if (node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON) {
        NSUInteger limit = CjguiReadonlyTextLineLimit(node);
        if (limit > 0) {
            container.maximumNumberOfLines = limit;
            container.lineBreakMode = node.textOverflow == 1
                ? NSLineBreakByTruncatingTail : NSLineBreakByClipping;
        }
    }
    [layoutManager addTextContainer:container];
    CjguiPreparedTextNodeLayout *prepared = [CjguiPreparedTextNodeLayout new];
    prepared.storage = storage;
    prepared.layoutManager = layoutManager;
    prepared.container = container;
    prepared.textRect = textRect;
    prepared.contentAlignX = node.contentAlignX;
    prepared.contentAlignY = node.contentAlignY;
    prepared.defaultLineHeight = CjguiComposableLineHeight(node.lineHeightPoints) > 0.0
        ? CjguiComposableLineHeight(node.lineHeightPoints) : ceil([layoutManager defaultLineHeightForFont:baseFont]);
    prepared.positionLease = positionLease;
    prepared.diagnosticSession = diagnosticSession;
    if (geometryBuilt) geometryBuilt();
    prepared.positionLines = [NSMutableDictionary dictionary];
    if (node.textOverflow == 1 && container.maximumNumberOfLines > 0)
        CjguiPrepareTerminalEllipsis(prepared);
    return prepared;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiPaintLayout(CjguiPreparedTextNodeLayout *geometry,NSAttributedString *paint){
    CjguiPreparedTextNodeLayout *p=[CjguiPreparedTextNodeLayout new];
    p.storage=geometry.storage;p.layoutManager=geometry.layoutManager;p.container=geometry.container;
    p.textRect=geometry.textRect;p.contentAlignX=geometry.contentAlignX;p.contentAlignY=geometry.contentAlignY;
    p.readonlyTextPaintFacts = geometry.readonlyTextPaintFacts;
    p.defaultLineHeight=geometry.defaultLineHeight;p.positionLease=geometry.positionLease;
    p.positionLines=geometry.positionLines;p.diagnosticSession=geometry.diagnosticSession;p.sourceScroll=geometry.sourceScroll;
    p.metricSignature=geometry.metricSignature;p.paintOverlay=paint;
    p.overflowPaintGlyphs=geometry.overflowPaintGlyphs;p.terminalEllipsisOrigin=geometry.terminalEllipsisOrigin;
    p.terminalSourceCharacters=geometry.terminalSourceCharacters;
    if(geometry.terminalEllipsis){
        NSRange range=geometry.terminalSourceCharacters;
        NSMutableAttributedString *suffix=[[paint attributedSubstringFromRange:range] mutableCopy];
        NSDictionary *last=paint.length ? [paint attributesAtIndex:range.length?NSMaxRange(range)-1:range.location effectiveRange:NULL] : @{};
        [suffix appendAttributedString:[[NSAttributedString alloc] initWithString:@"…" attributes:last]];
        p.terminalEllipsis=CjguiPaintLayout(geometry.terminalEllipsis,suffix);
    }
    return p;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateSealed(
    NSAttributedString *attributedBody, NSDictionary *description,
    NSArray<NSDictionary *> *temporaryAttributeRuns) {
    NSValue *containerSizeValue = description[@"container_size"];
    NSNumber *lineBreakValue = description[@"container_line_break"];
    NSNumber *maximumLinesValue = description[@"container_max_lines"];
    NSNumber *paddingValue = description[@"container_padding"];
    NSNumber *tracksWidthValue = description[@"container_tracks_width"];
    NSNumber *tracksHeightValue = description[@"container_tracks_height"];
    NSValue *textRectValue = description[@"text_rect"];
    if (!containerSizeValue || !lineBreakValue || !maximumLinesValue || !paddingValue ||
        !tracksWidthValue || !tracksHeightValue || !textRectValue) return nil;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attributedBody];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    layoutManager.allowsNonContiguousLayout = [description[@"lm_noncontiguous"] boolValue] &&
        ![description[@"sealed_contiguous_input"] boolValue];
    layoutManager.backgroundLayoutEnabled = [description[@"lm_background"] boolValue];
    layoutManager.usesFontLeading = [description[@"lm_font_leading"] boolValue];
    layoutManager.showsInvisibleCharacters = [description[@"lm_invisible"] boolValue];
    layoutManager.showsControlCharacters = [description[@"lm_controls"] boolValue];
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:containerSizeValue.sizeValue];
    container.lineFragmentPadding = paddingValue.doubleValue;
    container.lineBreakMode = (NSLineBreakMode)lineBreakValue.integerValue;
    container.maximumNumberOfLines = maximumLinesValue.unsignedIntegerValue;
    container.widthTracksTextView = tracksWidthValue.boolValue;
    container.heightTracksTextView = tracksHeightValue.boolValue;
    [layoutManager addTextContainer:container];
    for (NSDictionary *run in temporaryAttributeRuns) {
        NSRange range = [run[@"range"] rangeValue];
        NSDictionary *attributes = run[@"attributes"];
        if (range.location > storage.length || range.length > storage.length - range.location ||
            ![attributes isKindOfClass:NSDictionary.class]) return nil;
        if (range.length > 0) [layoutManager addTemporaryAttributes:attributes forCharacterRange:range];
    }
    CjguiPreparedTextNodeLayout *prepared = [CjguiPreparedTextNodeLayout new];
    prepared.storage = storage;
    prepared.layoutManager = layoutManager;
    prepared.container = container;
    prepared.textRect = textRectValue.rectValue;
    prepared.contentAlignX = [description[@"content_align_x"] longLongValue];
    prepared.contentAlignY = [description[@"content_align_y"] longLongValue];
    prepared.sourceScroll = [description[@"scroll"] doubleValue];
    prepared.positionLines = [NSMutableDictionary dictionary];
    prepared.defaultLineHeight = CjguiComposableLineHeight([description[@"line_height_points"] doubleValue]);
    if (prepared.defaultLineHeight == 0.0 && storage.length > 0) {
        NSFont *font = [storage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        if (font) prepared.defaultLineHeight = ceil([layoutManager defaultLineHeightForFont:font]);
    }
    if ([description[@"readonly_tail_ellipsis"] boolValue] &&
        container.maximumNumberOfLines > 0 && container.lineBreakMode == NSLineBreakByTruncatingTail)
        CjguiPrepareTerminalEllipsis(prepared);
    return prepared;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateForWorker(
    CjguiTextWorkerLayoutOptions settings, NSAttributedString *attributedBody,
    NSFont *baseFont, NSString *metricSignature, NSArray<NSDictionary *> *temporaryAttributeRuns) {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attributedBody];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    if (settings.sourceGraphConfigurationPresent) {
        layoutManager.allowsNonContiguousLayout = settings.layoutAllowsNonContiguous;
        layoutManager.usesFontLeading = settings.layoutUsesFontLeading;
        layoutManager.showsInvisibleCharacters = settings.layoutShowsInvisibleCharacters;
        layoutManager.showsControlCharacters = settings.layoutShowsControlCharacters;
    }
    layoutManager.backgroundLayoutEnabled = NO;
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:settings.containerSize];
    container.widthTracksTextView = NO;
    container.lineFragmentPadding = settings.sourceGraphConfigurationPresent ? settings.containerPadding : 0.0;
    if (settings.sourceGraphConfigurationPresent) {
        container.lineBreakMode = settings.containerLineBreakMode;
        container.maximumNumberOfLines = settings.containerMaximumNumberOfLines;
        container.heightTracksTextView = settings.containerHeightTracksTextView;
    }
    [layoutManager addTextContainer:container];
    for (NSDictionary *run in temporaryAttributeRuns ?: @[]) {
        NSRange range = [run[@"range"] rangeValue];
        NSDictionary *attributes = run[@"attributes"];
        if (range.location > storage.length || range.length > storage.length - range.location ||
            ![attributes isKindOfClass:NSDictionary.class]) return nil;
        if (range.length) [layoutManager addTemporaryAttributes:attributes forCharacterRange:range];
    }
    CjguiPreparedTextNodeLayout *prepared = [CjguiPreparedTextNodeLayout new];
    prepared.storage = storage;
    prepared.layoutManager = layoutManager;
    prepared.container = container;
    prepared.textRect = settings.textRect;
    prepared.metricSignature = metricSignature;
    prepared.positionLines = [NSMutableDictionary dictionary];
    prepared.defaultLineHeight = CjguiComposableLineHeight(settings.lineHeightPoints) > 0.0
        ? settings.lineHeightPoints : ceil([layoutManager defaultLineHeightForFont:baseFont]);
    return prepared;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextPreparationForceCompleteLayout(CjguiPreparedTextNodeLayout *layout) {
    if (!layout || !layout.storage || !layout.layoutManager || !layout.container) return NO;
    [layout.layoutManager ensureLayoutForTextContainer:layout.container];
    return layout.storage.length == 0 ||
        layout.layoutManager.firstUnlaidCharacterIndex >= layout.storage.length;
}

static const NSUInteger CjguiVisualNavMaxLinePositions = 8192;
static CjguiInternalRendererStatus
CjguiReadLineInsertionPointsEx(NSLayoutManager *lm, NSUInteger anchorChar, BOOL alternate,
                               NSUInteger *outCount, CGFloat **outPos, NSUInteger **outIdx);

// R2（Astra 裁决，2026-09-30）：平台行终止符判定（\n \r NEL U+2028 U+2029；
// CRLF 的后随位置前一字符是 \n，同样命中）。位置在硬终止符之后 ⇒ 该位置唯一
// 属于下一行（Downstream 语义）；软折行边界才有双侧渲染（Upstream 上一折出行末）。
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiIsHardLineTerminatorBefore(NSString *text, NSUInteger character) {
    if (character == 0 || character > text.length) return NO;
    unichar c = [text characterAtIndex:character - 1];
    return c == (unichar)'\n' || c == (unichar)'\r' ||
           c == (unichar)0x0085 || c == (unichar)0x2028 || c == (unichar)0x2029;
}

// R1（2026-09-30）：统一的行插入点读取——先以 NULL 缓冲从**同一查询行**取得
// 真实插入点数（SDK 契约：无容量参数，NULL=只计数；插入点数 ≤ 行字符数+1），
// 预算准入后才按 pointCount 精确分配并二次调用填充。旧行为按"命中行"容量
// 分配、却查询"anchorChar 所在行"（软折行末 anchor 已是下一行首）——宽短行
// 后接窄长折行时 heap-buffer-overflow（ASan 实证，asan-r1-red.log）。预算或
// 分配失败具名拒绝，调用方保状态；两次调用计数不一致（同布局不应发生）同样
// 具名拒绝，不以截短数组冒充预算。
static CjguiInternalRendererStatus
CjguiReadLineInsertionPoints(NSLayoutManager *lm, NSUInteger anchorChar,
                             NSUInteger *outCount, CGFloat **outPos, NSUInteger **outIdx) {
    return CjguiReadLineInsertionPointsEx(lm, anchorChar, NO, outCount, outPos, outIdx);
}

// Astra 裁决（正式）：primary 与 alternate **分别**有界读取（各自 NULL 取数→
// 预算准入→精确分配），不能拿 primary 的容量填 alternate。
static CjguiInternalRendererStatus
CjguiReadLineInsertionPointsEx(NSLayoutManager *lm, NSUInteger anchorChar, BOOL alternate,
                               NSUInteger *outCount, CGFloat **outPos, NSUInteger **outIdx) {
    *outCount = 0;
    *outPos = NULL;
    *outIdx = NULL;
    NSUInteger count = [lm getLineFragmentInsertionPointsForCharacterAtIndex:anchorChar
                                                           alternatePositions:alternate
                                                                inDisplayOrder:YES
                                                                    positions:NULL
                                                              characterIndexes:NULL];
    if (count == 0) return CJGUI_INTERNAL_RENDERER_OK;
    if (count > CjguiVisualNavMaxLinePositions) {
        return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
    }
    CGFloat *pos = (CGFloat *)calloc(count, sizeof(CGFloat));
    NSUInteger *idx = (NSUInteger *)calloc(count, sizeof(NSUInteger));
    if (!pos || !idx) {
        free(pos);
        free(idx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger filled = [lm getLineFragmentInsertionPointsForCharacterAtIndex:anchorChar
                                                               alternatePositions:alternate
                                                                    inDisplayOrder:YES
                                                                        positions:pos
                                                                  characterIndexes:idx];
    if (filled != count) {
        free(pos);
        free(idx);
        return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
    }
    *outCount = count;
    *outPos = pos;
    *outIdx = idx;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// A non-newline multiline EOF belongs to the primary insertion stop on the
// last laid-out line. Its line fragment width is the wrapping constraint.
CJGUI_MACOS_NATIVE_PRIVATE CGFloat CjguiMultilineTerminalInsertionX(NSLayoutManager *layout, NSUInteger length,
                                               NSUInteger glyph, NSRect line) {
    CGFloat *positions = NULL;
    NSUInteger *characters = NULL;
    NSUInteger count = 0;
    CGFloat x = NAN;
    if (CjguiReadLineInsertionPoints(layout, length - 1, &count, &positions, &characters) ==
        CJGUI_INTERNAL_RENDERER_OK) {
        for (NSUInteger i = 0; i < count; i++) {
            if (characters[i] == length && isfinite(positions[i])) {
                x = NSMinX(line) + positions[i];
                break;
            }
        }
    }
    free(positions);
    free(characters);
    if (isfinite(x)) return x;
    // Stay on the laid-out line's used area if TextKit has no available stop.
    return NSMaxX([layout lineFragmentUsedRectForGlyphAtIndex:glyph effectiveRange:NULL]);
}

#ifdef CJGUI_INTERNAL_TESTING
// ---- Astra 正式裁决：共同 accepted 停靠点解析器 ----
// 一行的一组停靠点：primary 与 alternate 各自有界读取（R1 同款 NULL 取数→
// 预算准入→精确分配），按显示序 x 归并；相同 charIndex 且 x 重合的 alternate
// 条目视为 primary 的**别名**（不增加一次按键停靠），不按 byte/x 盲目去重，
// 也不把 alternate 直接解释为 Upstream。
typedef struct {
    NSUInteger charIndex;   // UTF-16 边界
    uint8_t branch;         // 0 = primary，1 = alternate（独有条目）
    CGFloat x;
} CjguiStopPoint;

typedef struct {
    CjguiStopPoint *points; // 显示序（x 升序）
    NSUInteger count;
    NSUInteger lineLocation;
    NSUInteger lineLength;
    NSRange lineGlyphRange;
} CjguiStopLine;

static void CjguiFreeStopLine(CjguiStopLine *line) {
    if (line->points) free(line->points);
    line->points = NULL;
    line->count = 0;
}

// 解析一行（anchorChar 所属行）的停靠点。失败返回具名状态；调用方释放。
static CjguiInternalRendererStatus
CjguiResolveStopLine(NSLayoutManager *lm, NSString *text, NSUInteger anchorChar,
                     CjguiStopLine *outLine) {
    memset(outLine, 0, sizeof(*outLine));
    NSUInteger glyphCount = lm.numberOfGlyphs;
    if (glyphCount == 0) return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    NSUInteger anchorGlyph = MIN([lm glyphIndexForCharacterAtIndex:MIN(anchorChar, lm.textStorage.length ? lm.textStorage.length - 1 : 0)], glyphCount - 1);
    NSRange lineGlyphRange = NSMakeRange(0, 0);
    [lm lineFragmentRectForGlyphAtIndex:anchorGlyph effectiveRange:&lineGlyphRange];
    NSRange lineCharRange = [lm characterRangeForGlyphRange:lineGlyphRange actualGlyphRange:NULL];
    CGFloat *pPos = NULL; NSUInteger *pIdx = NULL; NSUInteger pCount = 0;
    CGFloat *aPos = NULL; NSUInteger *aIdx = NULL; NSUInteger aCount = 0;
    CjguiInternalRendererStatus st =
        CjguiReadLineInsertionPointsEx(lm, anchorChar, NO, &pCount, &pPos, &pIdx);
    if (st != CJGUI_INTERNAL_RENDERER_OK) { free(pPos); free(pIdx); return st; }
    st = CjguiReadLineInsertionPointsEx(lm, anchorChar, YES, &aCount, &aPos, &aIdx);
    if (st != CJGUI_INTERNAL_RENDERER_OK) {
        free(pPos); free(pIdx); free(aPos); free(aIdx);
        return st;
    }
    // 归并：primary 全保留；alternate 仅保留无 primary 别名（同 charIndex 且
    // x 重合 < 0.25pt）的条目。
    NSUInteger cap = pCount + aCount;
    CjguiStopPoint *merged = cap ? calloc(cap, sizeof(CjguiStopPoint)) : NULL;
    if (cap && !merged) {
        free(pPos); free(pIdx); free(aPos); free(aIdx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < pCount; i++) {
        merged[n].charIndex = pIdx[i]; merged[n].branch = 0; merged[n].x = pPos[i]; n++;
    }
    for (NSUInteger i = 0; i < aCount; i++) {
        BOOL aliased = NO;
        for (NSUInteger j = 0; j < pCount; j++) {
            if (pIdx[j] == aIdx[i] && fabs(pPos[j] - aPos[i]) < 0.25) { aliased = YES; break; }
        }
        if (!aliased) {
            merged[n].charIndex = aIdx[i]; merged[n].branch = 1; merged[n].x = aPos[i]; n++;
        }
    }
    // 显示序：x 升序，稳定。
    for (NSUInteger i = 1; i < n; i++) {
        CjguiStopPoint key = merged[i];
        NSUInteger j = i;
        while (j > 0 && merged[j - 1].x > key.x) { merged[j] = merged[j - 1]; j--; }
        merged[j] = key;
    }
    free(pPos); free(pIdx); free(aPos); free(aIdx);
    outLine->points = merged;
    outLine->count = n;
    outLine->lineLocation = lineCharRange.location;
    outLine->lineLength = lineCharRange.length;
    outLine->lineGlyphRange = lineGlyphRange;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// 在停靠点行内找 charIndex 的条目；branchIn(2=AUTO) 时取**首选**（primary 优先，
// 无 primary 条目才取 alternate），branchIn 0/1 时精确匹配该分支。
static BOOL CjguiStopLineFind(const CjguiStopLine *line, NSUInteger charIndex,
                              uint32_t branchIn, NSUInteger *outOrdinal) {
    NSUInteger best = NSNotFound;
    for (NSUInteger i = 0; i < line->count; i++) {
        if (line->points[i].charIndex != charIndex) continue;
        if (branchIn == 2) {
            if (best == NSNotFound || line->points[i].branch == 0) best = i;
            if (line->points[i].branch == 0) break;
        } else if (line->points[i].branch == branchIn) {
            best = i; break;
        }
    }
    if (best == NSNotFound) return NO;
    *outOrdinal = best;
    return YES;
}
#endif

// Accepted TextKit position table. Each line retains both platform groups and
// their aliases. The navigation graph follows platform display order within a
// group, rather than treating an alternate as an Upstream bit.
@interface CjguiPositionLine ()
@property(nonatomic, strong) NSData *primary;
@property(nonatomic, strong) NSData *alternate;
@property(nonatomic, strong) NSData *stops;
@property(nonatomic, assign) NSRange glyphs;
@property(nonatomic, assign) NSRange characters;
@property(nonatomic, assign) NSRect rect;
@property(nonatomic, assign) BOOL extra;
@end
@implementation CjguiPositionLine
@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPositionIsBoundary(NSString *text, NSUInteger character) {
    if (character > text.length) return NO;
    if (character == text.length) return YES;
    CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex((CFStringRef)text, character);
    return (NSUInteger)cluster.location == character;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutLineForGlyph(
    CjguiPreparedTextNodeLayout *p, NSUInteger glyph, BOOL extra, CjguiPositionLine **out, CjguiTextPositionReporter report) {
    NSLayoutManager *lm = p.layoutManager;
    NSRange glyphs = NSMakeRange(lm.numberOfGlyphs, 0);
    NSRect rect = lm.extraLineFragmentRect;
    NSRange chars = NSMakeRange(p.storage.length, 0);
    if (!extra && lm.numberOfGlyphs) {
        rect = [lm lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&glyphs];
        chars = [lm characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    } else if (NSIsEmptyRect(rect)) {
        rect = NSMakeRect(0, 0, p.textRect.size.width, p.defaultLineHeight);
    }
    NSNumber *key = @(extra ? UINT64_MAX : glyphs.location);
    CjguiPositionLine *cached = [p positionLineForKey:key];
    if (cached) {
        if (p.diagnosticSession && report) report(p, CjguiTextPositionCacheHit, 0);
        *out = cached;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t timingStarted = p.diagnosticSession && report
        ? report(p, CjguiTextPositionBuildStarted, 0) : 0;
    // Cache at most 32 bounded lines. Eviction invalidates no id: ids derive from
    // line+canonical ordinal and rebuilding the same immutable lease is exact.
    [p reservePositionLineSlot];
    CjguiPositionLine *line = [CjguiPositionLine new];
    line.glyphs = glyphs; line.characters = chars; line.rect = rect; line.extra = extra;
    if (extra || p.storage.length == 0) {
        CjguiPositionStop stop = {p.storage.length, 0, 0, 0};
        line.stops = [NSData dataWithBytes:&stop length:sizeof(stop)];
        line.primary = line.stops; line.alternate = [NSData data];
    } else {
        CGFloat *pos[2] = {NULL, NULL}; NSUInteger *idx[2] = {NULL, NULL}, counts[2] = {0,0};
        for (NSUInteger branch = 0; branch < 2; branch++) {
            CjguiInternalRendererStatus st = CjguiReadLineInsertionPointsEx(lm, chars.location,
                branch != 0, &counts[branch], &pos[branch], &idx[branch]);
            if (st != CJGUI_INTERNAL_RENDERER_OK) {
                for (NSUInteger b=0;b<2;b++) { free(pos[b]); free(idx[b]); }
                return st;
            }
        }
        NSMutableData *canonical = [NSMutableData data], *groups[2] = {[NSMutableData data], [NSMutableData data]};
        NSString *text = p.storage.string;
        NSUInteger logicalStart=0, logicalEnd=0, contentsEnd=0;
        [text getLineStart:&logicalStart end:&logicalEnd contentsEnd:&contentsEnd
                 forRange:NSMakeRange(chars.location,0)];
        BOOL endsHard = NSMaxRange(chars) == logicalEnd && contentsEnd < logicalEnd;
        for (NSUInteger branch=0;branch<2;branch++) {
            for (NSUInteger i=0;i<counts[branch];i++) {
                NSUInteger c = idx[branch][i];
                // Do not clamp a platform point into a different grapheme. CRLF,
                // combining clusters and non-BMP internal boundaries are skipped.
                if (!CjguiPositionIsBoundary(text,c) || c < chars.location || c > NSMaxRange(chars) ||
                    (endsHard && c > contentsEnd)) continue;
                CjguiPositionStop stop = {c, rect.origin.x + pos[branch][i], (uint32_t)branch, (uint32_t)i};
                [groups[branch] appendBytes:&stop length:sizeof(stop)];
                const CjguiPositionStop *old = canonical.bytes;
                BOOL alias = NO;
                for (NSUInteger j=0;j<canonical.length/sizeof(stop);j++) {
                    if (old[j].character==c && fabs(old[j].x-stop.x)<1e-7) { alias=YES; break; }
                }
                if (!alias) [canonical appendBytes:&stop length:sizeof(stop)];
            }
        }
        for (NSUInteger b=0;b<2;b++) { free(pos[b]); free(idx[b]); }
        if (canonical.length == 0) return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
        line.stops = canonical; line.primary=groups[0]; line.alternate=groups[1];
    }
    [p rememberPositionLine:line forKey:key];
    if (p.diagnosticSession && report) report(p, CjguiTextPositionBuilt, timingStarted);
    *out=line;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiPositionStopId(CjguiPositionLine *line, NSUInteger ordinal) {
    return line.extra ? (UINT64_C(1)<<63) : ((uint64_t)(line.glyphs.location+1)<<16)|(ordinal+1);
}
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionFind(CjguiPositionLine *line, NSUInteger character, uint32_t branch) {
    const CjguiPositionStop *s=line.stops.bytes;
    NSUInteger count=line.stops.length/sizeof(*s), fallback=NSNotFound;
    for (NSUInteger i=0;i<count;i++) if (s[i].character==character) {
        if (branch==2 && s[i].branch==0) return i;
        if (branch==s[i].branch) return i;
        if (fallback==NSNotFound) fallback=i;
    }
    return branch==2 ? fallback : NSNotFound;
}
// Map a platform point back by full geometry, including alias groups. A
// character may own several distinct bidi stops; it must never choose a
// different-x point merely because byte and branch happen to match.
static NSUInteger CjguiPositionFindPoint(CjguiPositionLine *line, CjguiPositionStop point) {
    const CjguiPositionStop *s=line.stops.bytes;
    NSUInteger alias=NSNotFound;
    for (NSUInteger i=0;i<line.stops.length/sizeof(*s);i++) {
        if (s[i].character!=point.character || fabs(s[i].x-point.x)>=1e-7) continue;
        if (s[i].branch==point.branch) return i;
        alias=i;
    }
    return alias;
}

CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionStepWithinLine(CjguiPositionLine *line, NSUInteger ordinal, BOOL forward) {
    const CjguiPositionStop *s=line.stops.bytes;
    CjguiPositionStop current=s[ordinal];
    NSData *group=current.branch ? line.alternate : line.primary;
    const CjguiPositionStop *g=group.bytes;
    NSUInteger n=group.length/sizeof(*g);
    for (NSUInteger i=0;i<n;i++) {
        if (g[i].character!=current.character || fabs(g[i].x-current.x)>=1e-7) continue;
        NSInteger next=(NSInteger)i+(forward ? 1 : -1);
        return next>=0 && (NSUInteger)next<n ? CjguiPositionFindPoint(line,g[next]) : NSNotFound;
    }
    return NSNotFound;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutResolvePosition(
    CjguiPreparedTextNodeLayout *p, NSUInteger character, uint32_t side,
    uint64_t lease, uint64_t id, CjguiPositionLine **outLine, NSUInteger *outOrdinal, CjguiTextPositionReporter report) {
    NSLayoutManager *lm=p.layoutManager;
    BOOL extra = p.storage.length==0 || (character==p.storage.length && !NSIsEmptyRect(lm.extraLineFragmentRect));
    NSUInteger glyph=0;
    if (id) {
        if (lease!=p.positionLease) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        extra=(id>>63)!=0;
        glyph=extra ? 0 : (NSUInteger)((id>>16)-1);
        if (!extra && glyph>=lm.numberOfGlyphs) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    } else if (!extra) {
        glyph=[lm glyphIndexForCharacterAtIndex:MIN(character,p.storage.length-1)];
    }
    CjguiPositionLine *line=nil;
    CjguiInternalRendererStatus st=CjguiTextLayoutLineForGlyph(p,glyph,extra,&line, report);
    if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
    if (!id && side==0 && !extra && character==line.characters.location && line.glyphs.location>0) {
        NSUInteger a=0,b=0,e=0;
        [p.storage.string getLineStart:&a end:&b contentsEnd:&e forRange:NSMakeRange(character,0)];
        // A preceding hard terminator belongs to another logical boundary.
        BOOL afterHard = character==a && character>0;
        if (!afterHard) {
            CjguiPositionLine *previous=nil;
            st=CjguiTextLayoutLineForGlyph(p,line.glyphs.location-1,NO,&previous, report);
            if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
            if (NSMaxRange(previous.characters)==character && CjguiPositionFind(previous,character,2)!=NSNotFound) line=previous;
        }
    }
    NSUInteger ordinal=id ? (extra ? 0 : (NSUInteger)((id&0xffff)-1)) : CjguiPositionFind(line,character,2);
    if (ordinal>=line.stops.length/sizeof(CjguiPositionStop)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    const CjguiPositionStop *points=line.stops.bytes;
    if (points[ordinal].character!=character) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    *outLine=line; *outOrdinal=ordinal; return CJGUI_INTERNAL_RENDERER_OK;
}
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionNearest(CjguiPositionLine *line, double x) {
    const CjguiPositionStop *s=line.stops.bytes;
    NSUInteger count=line.stops.length/sizeof(*s), best=0;
    double distance=DBL_MAX;
    for (NSUInteger i=0;i<count;i++) {
        double d=fabs(s[i].x-x);
        if (d<distance-1e-7 || (fabs(d-distance)<1e-7 && s[i].branch==0)) { best=i; distance=d; }
    }
    return best;
}
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutAdjacentLine(CjguiPreparedTextNodeLayout *p,
    CjguiPositionLine *line, BOOL forward, CjguiPositionLine **out, BOOL *boundary, CjguiTextPositionReporter report) {
    NSUInteger glyphs=p.layoutManager.numberOfGlyphs;
    *boundary=NO;
    if (!forward) {
        if (line.extra && glyphs) return CjguiTextLayoutLineForGlyph(p,glyphs-1,NO,out, report);
        if (line.glyphs.location==0) { *boundary=YES; return CJGUI_INTERNAL_RENDERER_OK; }
        return CjguiTextLayoutLineForGlyph(p,line.glyphs.location-1,NO,out, report);
    }
    NSUInteger next=NSMaxRange(line.glyphs);
    if (!line.extra && next<glyphs) return CjguiTextLayoutLineForGlyph(p,next,NO,out, report);
    if (!line.extra && !NSIsEmptyRect(p.layoutManager.extraLineFragmentRect))
        return CjguiTextLayoutLineForGlyph(p,0,YES,out, report);
    *boundary=YES; return CJGUI_INTERNAL_RENDERER_OK;
}
