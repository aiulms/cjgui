// Shared operation and editing form AppKit projection and input adapters.

// ---- shared-operation text/input overlay ----
//
// The overlay is deliberately a projection. It receives human input and
// displays the latest POD state supplied by Cangjie; it never owns or mutates
// application records. All user intent returns through pumpEvent.

@interface CJGuiInternalSharedOperationOverlay : NSView
@property(nonatomic, weak) CJGuiInternalSession *session;
@property(nonatomic, assign) uint32_t recordCount;
@property(nonatomic, assign) CjguiInternalRendererSharedOperationState state;
@property(nonatomic, strong) NSMutableArray<NSString *> *titles;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalSharedOperationAccessibilityAction *> *accessibilityActions;
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session;
- (void)setRecordCountForProjection:(uint32_t)recordCount;
- (void)setTitle:(NSString *)title atIndex:(uint32_t)recordIndex;
- (void)setProjectionState:(CjguiInternalRendererSharedOperationState)state;
- (void)queueInteraction:(uint32_t)kind index:(uint32_t)index;
- (void)queueViewportInteraction:(uint32_t)kind;
- (NSString *)titleForRecordAtIndex:(uint32_t)recordIndex;
- (BOOL)isRecordMarkedAtIndex:(uint32_t)recordIndex;
@end

@implementation CJGuiInternalSharedOperationAccessibilityAction

- (instancetype)initWithOverlay:(CJGuiInternalSharedOperationOverlay *)overlay
                     recordIndex:(uint32_t)recordIndex
                     marksRecord:(BOOL)marksRecord {
    self = [super init];
    if (!self) {
        return nil;
    }
    self.overlay = overlay;
    self.recordIndex = recordIndex;
    self.marksRecord = marksRecord;
    return self;
}

- (id)accessibilityParent {
    return self.overlay;
}

- (NSAccessibilityRole)accessibilityRole {
    return self.marksRecord ? NSAccessibilityCheckBoxRole : NSAccessibilityButtonRole;
}

- (NSString *)accessibilityLabel {
    NSString *title = [self.overlay titleForRecordAtIndex:self.recordIndex];
    return self.marksRecord
        ? [NSString stringWithFormat:@"Mark %@", title]
        : [NSString stringWithFormat:@"Select %@", title];
}

- (id)accessibilityValue {
    if (self.marksRecord) {
        return @([self.overlay isRecordMarkedAtIndex:self.recordIndex]);
    }
    return nil;
}

- (BOOL)isAccessibilityEnabled {
    // NSAccessibilityElement does not infer enabledness from
    // accessibilityPerformPress. This action is usable exactly while its
    // projection and bounded record slot remain valid.
    return self.overlay != nil && self.recordIndex < self.overlay.recordCount;
}

- (NSRect)accessibilityFrame {
    CJGuiInternalSharedOperationOverlay *overlay = self.overlay;
    if (!overlay) {
        return NSZeroRect;
    }
    CGFloat y = 75.0 + (CGFloat)self.recordIndex * 44.0;
    NSRect localFrame = self.marksRecord
        ? NSMakeRect(20.0, y + 3.0, 33.0, 30.0)
        : NSMakeRect(58.0, y + 3.0, MAX(0.0, overlay.bounds.size.width - 78.0), 30.0);
    return NSAccessibilityFrameInView(overlay, localFrame);
}

- (BOOL)accessibilityPerformPress {
    CJGuiInternalSharedOperationOverlay *overlay = self.overlay;
    if (!overlay) {
        return NO;
    }
    [overlay queueInteraction:self.marksRecord
        ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_TOGGLE_RECORD
        : CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_SELECT_RECORD
                         index:self.recordIndex];
    return YES;
}

@end

@implementation CJGuiInternalSharedOperationOverlay

- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    self = [super initWithFrame:frame];
    if (!self) {
        return nil;
    }
    self.session = session;
    self.titles = [NSMutableArray array];
    self.accessibilityActions = [NSMutableArray array];
    self.wantsLayer = YES;
    self.layer.backgroundColor = NSColor.clearColor.CGColor;
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (void)setRecordCountForProjection:(uint32_t)recordCount {
    // The C ABI validates this as a bounded visible viewport. Do not silently
    // truncate here: a caller accidentally treating this as total data must
    // fail at the ABI boundary rather than receive a misleading projection.
    self.recordCount = recordCount;
    while (self.titles.count < self.recordCount) {
        [self.titles addObject:@"Untitled record"];
    }
    while (self.accessibilityActions.count < self.recordCount * 2) {
        uint32_t actionIndex = (uint32_t)(self.accessibilityActions.count / 2);
        BOOL marksRecord = (self.accessibilityActions.count % 2) == 1;
        [self.accessibilityActions addObject:
            [[CJGuiInternalSharedOperationAccessibilityAction alloc] initWithOverlay:self
                                                                          recordIndex:actionIndex
                                                                          marksRecord:marksRecord]];
    }
    while (self.accessibilityActions.count > self.recordCount * 2) {
        [self.accessibilityActions removeLastObject];
    }
    [self setNeedsDisplay:YES];
}

- (void)setTitle:(NSString *)title atIndex:(uint32_t)recordIndex {
    if (recordIndex >= self.recordCount) {
        return;
    }
    self.titles[recordIndex] = title ?: @"Untitled record";
    [self setNeedsDisplay:YES];
}

- (void)setProjectionState:(CjguiInternalRendererSharedOperationState)state {
    self.state = state;
    [self setNeedsDisplay:YES];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}

- (NSString *)accessibilityLabel {
    return @"CJGUI shared operation list";
}

- (NSArray<id> *)accessibilityChildren {
    return [self.accessibilityActions copy];
}

- (NSString *)titleForRecordAtIndex:(uint32_t)recordIndex {
    if (recordIndex >= self.titles.count) {
        return @"Untitled record";
    }
    return self.titles[recordIndex];
}

- (BOOL)isRecordMarkedAtIndex:(uint32_t)recordIndex {
    if (recordIndex >= self.recordCount) {
        return NO;
    }
    return (self.state.markedRecordMask & (UINT64_C(1) << recordIndex)) != 0;
}

- (NSDictionary<NSAttributedStringKey, id> *)bodyAttributes {
    return @{
        NSFontAttributeName: [NSFont systemFontOfSize:15.0],
        NSForegroundColorAttributeName: NSColor.labelColor
    };
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor colorWithCalibratedWhite:0.97 alpha:0.94] setFill];
    NSRectFill(self.bounds);

    NSDictionary *headingAttributes = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:19.0],
        NSForegroundColorAttributeName: NSColor.labelColor
    };
    [@"CJGUI shared operation list" drawAtPoint:NSMakePoint(22, 18)
                                   withAttributes:headingAttributes];
    [@"Click a row to select it. Click its box or press Space to mark it. Scroll or use Page Up/Down to browse."
        drawAtPoint:NSMakePoint(22, 45)
     withAttributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:12.0],
        NSForegroundColorAttributeName: NSColor.secondaryLabelColor
     }];

    for (uint32_t index = 0; index < self.recordCount; index++) {
        CGFloat y = 75.0 + (CGFloat)index * 44.0;
        BOOL selected = self.state.selectedRecordIndex == index;
        BOOL marked = (self.state.markedRecordMask & (UINT64_C(1) << index)) != 0;
        NSRect rowRect = NSMakeRect(14, y, MAX(0, self.bounds.size.width - 28), 36);
        if (selected) {
            [[NSColor selectedContentBackgroundColor] setFill];
            NSBezierPath *selection = [NSBezierPath bezierPathWithRoundedRect:rowRect
                                                                        xRadius:6
                                                                        yRadius:6];
            [selection fill];
        }

        NSString *mark = marked ? @"☑" : @"☐";
        NSDictionary *rowAttributes = [self bodyAttributes];
        if (selected) {
            rowAttributes = @{
                NSFontAttributeName: [NSFont systemFontOfSize:15.0],
                NSForegroundColorAttributeName: NSColor.alternateSelectedControlTextColor
            };
        }
        [mark drawAtPoint:NSMakePoint(25, y + 8) withAttributes:rowAttributes];
        NSString *title = self.titles[index];
        [title drawAtPoint:NSMakePoint(58, y + 9) withAttributes:rowAttributes];
    }

    uint32_t firstVisible = self.state.totalRecordCount == 0
        ? 0
        : self.state.viewportStart + 1;
    uint32_t lastVisible = self.state.viewportStart + self.recordCount;
    NSString *viewportLabel = [NSString stringWithFormat:@"Showing %u-%u of %u",
        firstVisible, lastVisible, self.state.totalRecordCount];
    [viewportLabel drawAtPoint:NSMakePoint(MAX(260, self.bounds.size.width - 190), 21)
                  withAttributes:@{
        NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11.0 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: NSColor.secondaryLabelColor
    }];

    NSString *footer = [NSString stringWithFormat:@"Version %llu · selected record %lld",
                         self.state.version, self.state.selectedRecordId];
    [footer drawAtPoint:NSMakePoint(22, MAX(75, self.bounds.size.height - 30))
         withAttributes:@{
            NSFontAttributeName: [NSFont monospacedSystemFontOfSize:12.0 weight:NSFontWeightRegular],
            NSForegroundColorAttributeName: NSColor.secondaryLabelColor
         }];
}

- (void)queueInteraction:(uint32_t)kind index:(uint32_t)index {
    CJGuiInternalSession *session = self.session;
    if (!session || index >= self.recordCount) {
        return;
    }
    (void)CjguiEnqueueInteraction(session, kind, index, @"", 0, 0);
}

- (void)queueViewportInteraction:(uint32_t)kind {
    CJGuiInternalSession *session = self.session;
    if (!session) {
        return;
    }
    (void)CjguiEnqueueInteraction(session, kind, 0, @"", 0, 0);
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (point.y < 75.0) {
        return;
    }
    uint32_t index = (uint32_t)((point.y - 75.0) / 44.0);
    if (index >= self.recordCount) {
        return;
    }
    if (point.x < 58.0) {
        [self queueInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_TOGGLE_RECORD index:index];
    } else {
        [self queueInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_SELECT_RECORD index:index];
    }
}

- (void)scrollWheel:(NSEvent *)event {
    if (event.scrollingDeltaY > 0.0) {
        [self queueViewportInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_PREVIOUS];
    } else if (event.scrollingDeltaY < 0.0) {
        [self queueViewportInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_NEXT];
    }
}

- (void)keyDown:(NSEvent *)event {
    if (self.recordCount == 0) {
        return;
    }
    uint32_t selectedIndex = self.state.selectedRecordIndex;
    if (selectedIndex >= self.recordCount) {
        selectedIndex = 0;
    }
    if (event.keyCode == 116) {
        [self queueViewportInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_PREVIOUS];
        return;
    }
    if (event.keyCode == 121) {
        [self queueViewportInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_NEXT];
        return;
    }
    if (event.keyCode == 125 && selectedIndex + 1 < self.recordCount) {
        [self queueInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_SELECT_RECORD
                         index:selectedIndex + 1];
        return;
    }
    if (event.keyCode == 126 && selectedIndex > 0) {
        [self queueInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_SELECT_RECORD
                         index:selectedIndex - 1];
        return;
    }
    if (event.keyCode == 49 || event.keyCode == 36) {
        [self queueInteraction:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_TOGGLE_RECORD
                         index:selectedIndex];
    }
}

@end

// ---- shared-editing self-drawn form overlay ----
//
// The visible surface is rendered by this NSView. NSTextView is retained only
// as an off-canvas macOS text-input proxy: it supplies IME, clipboard,
// deletion and UTF-16 selection services, but never presents a field or owns
// application content. Cangjie remains the sole applied/draft truth owner.

@class CJGuiInternalSharedEditingFormAccessibilityAction;

@interface CJGuiInternalSharedEditingFormOverlay : NSView <NSTextViewDelegate>
@property(nonatomic, weak) CJGuiInternalSession *session;
@property(nonatomic, assign) uint32_t fieldCount;
@property(nonatomic, strong) NSMutableArray<NSString *> *fieldLabels;
@property(nonatomic, strong) NSMutableArray<NSString *> *draftTexts;
@property(nonatomic, strong) NSMutableArray<NSString *> *validationErrors;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *editorKinds;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalSharedEditingFormAccessibilityAction *> *accessibilityActions;
@property(nonatomic, strong) NSTextView *inputProxy;
@property(nonatomic, assign) BOOL collectionEnabled;
@property(nonatomic, assign) uint32_t collectionRowCount;
@property(nonatomic, strong) NSMutableArray<NSString *> *collectionTitles;
@property(nonatomic, assign) uint32_t collectionSelectedRow;
@property(nonatomic, assign) uint32_t collectionViewportStart;
@property(nonatomic, assign) uint32_t collectionTotalCount;
@property(nonatomic, copy) NSString *collectionFilterText;
@property(nonatomic, copy) NSString *statusText;
@property(nonatomic, copy) NSString *inputNotice;
@property(nonatomic, assign) NSInteger activeTextFieldIndex;
@property(nonatomic, assign) BOOL applyingProjection;
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session;
- (void)setFieldCountForProjection:(uint32_t)fieldCount;
- (void)setFieldAtIndex:(uint32_t)index label:(NSString *)label draftText:(NSString *)draftText
                   error:(NSString *)error editorKind:(uint32_t)editorKind focused:(BOOL)focused
          selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd;
- (void)setStatus:(NSString *)status;
- (NSRect)fieldRectAtIndex:(uint32_t)index;
- (NSRect)applyRect;
- (NSRect)cancelRect;
- (NSRect)collectionRowRectAtIndex:(uint32_t)index;
- (NSRect)collectionCreateRect;
- (NSRect)collectionCopyRect;
- (NSRect)collectionDeleteRect;
- (NSRect)collectionPreviousRect;
- (NSRect)collectionNextRect;
- (NSRect)collectionUndoRect;
- (NSRect)collectionRedoRect;
- (NSRect)collectionSaveRect;
- (NSRect)collectionSaveAsRect;
- (NSRect)collectionOpenRect;
- (NSRect)collectionNewRect;
- (NSRect)collectionDiscardRect;
- (NSRect)collectionCloseRect;
- (NSRect)collectionFilterRect;
- (NSString *)labelAtIndex:(uint32_t)index;
- (NSString *)draftAtIndex:(uint32_t)index;
- (uint32_t)editorKindAtIndex:(uint32_t)index;
- (void)focusTextFieldAtIndex:(uint32_t)index selection:(NSRange)selection enqueueFocus:(BOOL)enqueueFocus;
- (void)toggleBooleanAtIndex:(uint32_t)index;
- (void)accessibilitySetText:(NSString *)text atIndex:(uint32_t)index;
- (void)queue:(uint32_t)kind index:(uint32_t)index text:(NSString *)text selection:(NSRange)selection;
- (void)setCollectionEnabled:(BOOL)enabled visibleRecordCount:(uint32_t)visibleRecordCount;
- (void)setCollectionRowAtIndex:(uint32_t)index title:(NSString *)title selected:(BOOL)selected viewportStart:(uint32_t)viewportStart totalRecordCount:(uint32_t)totalRecordCount;
- (void)setCollectionFilter:(NSString *)filterText;
- (void)focusCollectionFilterEnqueue:(BOOL)enqueue;
- (void)accessibilitySetCollectionFilter:(NSString *)filterText;
- (void)chooseOpenFile;
- (void)chooseSaveAsFile;
- (void)rebuildAccessibilityActions;
@end

@interface CJGuiInternalSharedEditingFormAccessibilityAction : NSAccessibilityElement
@property(nonatomic, weak) CJGuiInternalSharedEditingFormOverlay *overlay;
@property(nonatomic, assign) uint32_t fieldIndex;
@property(nonatomic, assign) uint32_t actionKind;
- (instancetype)initWithOverlay:(CJGuiInternalSharedEditingFormOverlay *)overlay
                      fieldIndex:(uint32_t)fieldIndex actionKind:(uint32_t)actionKind;
@end

// Keep the document consumer's text summary bounded at the Cangjie/native
// boundary. This bridge intentionally exposes only a scalar byte count; the
// caller owns the source and native retains no pointer after returning.
CjguiInternalRendererStatus
cjgui_internal_renderer_composed_prefix_utf8_length(
    const char *utf8, uint64_t inputBytes, uint64_t maxOutputBytes,
    uint64_t maxClusters, uint8_t inputComplete, uint64_t *outPrefixBytes) {
    if (!outPrefixBytes || (!utf8 && inputBytes > 0)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outPrefixBytes = 0;
    if (inputBytes == 0 || maxOutputBytes == 0 || maxClusters == 0) {
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    const uint64_t scanLimit = 2048;
    // The Cangjie wrapper supplies a scalar-safe window. Do not repair or
    // repeatedly shorten arbitrary bytes here: a native internal caller that
    // violates the bound/encoding contract receives an explicit failure.
    if (inputBytes > scanLimit) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    NSString *value = [[NSString alloc] initWithBytes:utf8 length:(NSUInteger)inputBytes
                                             encoding:NSUTF8StringEncoding];
    if (!value) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    BOOL complete = inputComplete != 0;
    uint64_t prefixBytes = 0;
    uint64_t clusterCount = 0;
    for (NSUInteger location = 0; location < value.length && clusterCount < maxClusters;) {
        NSRange range = [value rangeOfComposedCharacterSequenceAtIndex:location];
        if (!complete && NSMaxRange(range) >= value.length) break;
        NSString *cluster = [value substringWithRange:range];
        NSUInteger clusterBytes = [cluster lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if ((uint64_t)clusterBytes > maxOutputBytes - MIN(prefixBytes, maxOutputBytes)) break;
        prefixBytes += (uint64_t)clusterBytes;
        clusterCount += 1;
        location = NSMaxRange(range);
    }
    *outPrefixBytes = prefixBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static NSRange CjguiComposedSelection(NSString *text, NSUInteger start, NSUInteger end) {
    NSUInteger length = text.length;
    start = MIN(start, length);
    end = MIN(MAX(end, start), length);
    if (start > 0 && start < length) {
        NSRange composed = [text rangeOfComposedCharacterSequenceAtIndex:start];
        if (start != composed.location && start != NSMaxRange(composed)) start = composed.location;
    }
    if (end > 0 && end < length) {
        NSRange composed = [text rangeOfComposedCharacterSequenceAtIndex:end];
        if (end != composed.location && end != NSMaxRange(composed)) end = NSMaxRange(composed);
    }
    return NSMakeRange(start, end - start);
}

@implementation CJGuiInternalSharedEditingFormAccessibilityAction

- (instancetype)initWithOverlay:(CJGuiInternalSharedEditingFormOverlay *)overlay
                      fieldIndex:(uint32_t)fieldIndex actionKind:(uint32_t)actionKind {
    self = [super init];
    if (!self) return nil;
    self.overlay = overlay;
    self.fieldIndex = fieldIndex;
    self.actionKind = actionKind;
    return self;
}

- (id)accessibilityParent { return self.overlay; }
- (id)accessibilityWindow { return self.overlay.window; }
- (id)accessibilityTopLevelUIElement { return self.overlay.window; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole {
    if (self.actionKind == 0 && [self.overlay editorKindAtIndex:self.fieldIndex] == 3) return NSAccessibilityCheckBoxRole;
    if (self.actionKind == 18) return NSAccessibilityTextFieldRole;
    if (self.actionKind != 0) return NSAccessibilityButtonRole;
    return NSAccessibilityTextFieldRole;
}
- (NSString *)accessibilityLabel {
    if (self.actionKind == 2) return @"应用草稿";
    if (self.actionKind == 3) return @"取消并重载";
    if (self.actionKind == 4) return self.fieldIndex < self.overlay.collectionTitles.count ? self.overlay.collectionTitles[self.fieldIndex] : @"记录";
    if (self.actionKind == 5) return @"新增记录";
    if (self.actionKind == 6) return @"删除记录";
    if (self.actionKind == 7) return @"上一页";
    if (self.actionKind == 8) return @"下一页";
    if (self.actionKind == 9) return @"撤销";
    if (self.actionKind == 10) return @"重做";
    if (self.actionKind == 11) return @"保存";
    if (self.actionKind == 12) return @"复制记录";
    if (self.actionKind == 13) return @"新建规则集";
    if (self.actionKind == 14) return @"打开规则集";
    if (self.actionKind == 15) return @"另存为";
    if (self.actionKind == 16) return @"放弃未保存内容";
    if (self.actionKind == 17) return @"关闭窗口";
    if (self.actionKind == 18) return @"筛选记录";
    return [self.overlay labelAtIndex:self.fieldIndex];
}
- (id)accessibilityValue {
    if (self.actionKind == 0 && [self.overlay editorKindAtIndex:self.fieldIndex] == 3) return @([[self.overlay draftAtIndex:self.fieldIndex] isEqualToString:@"true"]);
    if (self.actionKind == 4) return @(self.overlay.collectionSelectedRow == self.fieldIndex);
    if (self.actionKind == 18) return self.overlay.collectionFilterText;
    if (self.actionKind == 0) return [self.overlay draftAtIndex:self.fieldIndex];
    return nil;
}
- (BOOL)isAccessibilityEnabled { return self.overlay != nil; }
- (BOOL)accessibilityIsAttributeSettable:(NSAccessibilityAttributeName)attribute {
    if (![attribute isEqualToString:NSAccessibilityValueAttribute]) return NO;
    if (self.actionKind == 18) return YES;
    return self.actionKind == 0 && [self.overlay editorKindAtIndex:self.fieldIndex] != 3;
}
- (NSArray<NSAccessibilityActionName> *)accessibilityActionNames {
    if (self.actionKind != 0 || [self.overlay editorKindAtIndex:self.fieldIndex] == 3) {
        return @[ NSAccessibilityPressAction ];
    }
    return @[];
}
- (void)accessibilityPerformAction:(NSAccessibilityActionName)action {
    if ([action isEqualToString:NSAccessibilityPressAction]) [self accessibilityPerformPress];
}
- (NSRect)accessibilityFrame {
    if (!self.overlay) return NSZeroRect;
    // Use an explicit view-to-window-to-screen conversion. This keeps the
    // self-drawn controls operable by macOS accessibility clients; returning
    // only a parent-space rectangle made them discoverable but unclickable.
    NSRect inWindow = [self.overlay convertRect:[self accessibilityFrameInParentSpace] toView:nil];
    return [self.overlay.window convertRectToScreen:inWindow];
}
- (NSPoint)accessibilityPosition { return [self accessibilityFrame].origin; }
- (NSSize)accessibilitySize { return [self accessibilityFrame].size; }
- (NSRect)accessibilityFrameInParentSpace {
    if (!self.overlay) return NSZeroRect;
    return self.actionKind == 2 ? [self.overlay applyRect] :
        self.actionKind == 3 ? [self.overlay cancelRect] :
        self.actionKind == 4 ? [self.overlay collectionRowRectAtIndex:self.fieldIndex] :
        self.actionKind == 5 ? [self.overlay collectionCreateRect] :
        self.actionKind == 6 ? [self.overlay collectionDeleteRect] :
        self.actionKind == 7 ? [self.overlay collectionPreviousRect] :
        self.actionKind == 8 ? [self.overlay collectionNextRect] :
        self.actionKind == 9 ? [self.overlay collectionUndoRect] :
        self.actionKind == 10 ? [self.overlay collectionRedoRect] :
        self.actionKind == 11 ? [self.overlay collectionSaveRect] :
        self.actionKind == 12 ? [self.overlay collectionCopyRect] :
        self.actionKind == 13 ? [self.overlay collectionNewRect] :
        self.actionKind == 14 ? [self.overlay collectionOpenRect] :
        self.actionKind == 15 ? [self.overlay collectionSaveAsRect] :
        self.actionKind == 16 ? [self.overlay collectionDiscardRect] :
        self.actionKind == 17 ? [self.overlay collectionCloseRect] :
        self.actionKind == 18 ? [self.overlay collectionFilterRect] :
        [self.overlay fieldRectAtIndex:self.fieldIndex];
}
- (BOOL)accessibilityPerformPress {
    if (!self.overlay) return NO;
    if (self.actionKind == 2) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_APPLY index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 3) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_CANCEL index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 4) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SELECT index:self.fieldIndex text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 5) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CREATE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 6) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DELETE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 7) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_PREVIOUS_PAGE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 8) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEXT_PAGE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 9) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_UNDO index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 10) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_REDO index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 11) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SAVE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 12) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_COPY index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 13) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEW index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 14) {
        [self.overlay chooseOpenFile];
    } else if (self.actionKind == 15) {
        [self.overlay chooseSaveAsFile];
    } else if (self.actionKind == 16) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DISCARD index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 17) {
        [self.overlay queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CLOSE index:0 text:@"" selection:NSMakeRange(0, 0)];
    } else if (self.actionKind == 18) {
        [self.overlay focusCollectionFilterEnqueue:YES];
    } else if ([self.overlay editorKindAtIndex:self.fieldIndex] == 3) {
        [self.overlay toggleBooleanAtIndex:self.fieldIndex];
    } else {
        [self.overlay focusTextFieldAtIndex:self.fieldIndex selection:NSMakeRange(0, 0) enqueueFocus:YES];
    }
    return YES;
}
- (void)accessibilitySetValue:(id)value {
    if (self.actionKind == 18 && [value isKindOfClass:[NSString class]]) {
        [self.overlay accessibilitySetCollectionFilter:value];
        return;
    }
    if (self.actionKind == 0 && [value isKindOfClass:[NSString class]]) {
        [self.overlay accessibilitySetText:value atIndex:self.fieldIndex];
    } else if (self.actionKind == 0 && [self.overlay editorKindAtIndex:self.fieldIndex] == 3 && [value respondsToSelector:@selector(boolValue)]) {
        BOOL desired = [value boolValue];
        BOOL current = [[self.overlay draftAtIndex:self.fieldIndex] isEqualToString:@"true"];
        if (desired != current) [self.overlay toggleBooleanAtIndex:self.fieldIndex];
    }
}

@end

@implementation CJGuiInternalSharedEditingFormOverlay

- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.session = session;
    self.fieldLabels = [NSMutableArray array];
    self.draftTexts = [NSMutableArray array];
    self.validationErrors = [NSMutableArray array];
    self.editorKinds = [NSMutableArray array];
    self.accessibilityActions = [NSMutableArray array];
    self.statusText = @"";
    self.inputNotice = @"";
    self.collectionEnabled = NO;
    self.collectionTitles = [NSMutableArray array];
    self.collectionSelectedRow = UINT32_MAX;
    self.collectionViewportStart = 0;
    self.collectionTotalCount = 0;
    self.collectionFilterText = @"";
    self.activeTextFieldIndex = NSNotFound;
    self.wantsLayer = YES;
    self.layer.backgroundColor = NSColor.clearColor.CGColor;
    self.inputProxy = [[NSTextView alloc] initWithFrame:NSMakeRect(-2.0, -2.0, 1.0, 1.0)];
    self.inputProxy.delegate = self;
    self.inputProxy.drawsBackground = NO;
    self.inputProxy.alphaValue = 0.01;
    self.inputProxy.editable = YES;
    self.inputProxy.selectable = YES;
    self.inputProxy.richText = NO;
    self.inputProxy.usesRuler = NO;
    [self addSubview:self.inputProxy];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(inputProxySelectionDidChange:)
                                                 name:NSTextViewDidChangeSelectionNotification
                                               object:self.inputProxy];
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isAccessibilityElement { return NO; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return @"CJGUI shared editing form"; }
- (NSArray<id> *)accessibilityChildren { return [self.accessibilityActions copy]; }

- (void)setFieldCountForProjection:(uint32_t)fieldCount {
    self.fieldCount = fieldCount;
    while (self.fieldLabels.count < fieldCount) {
        uint32_t index = (uint32_t)self.fieldLabels.count;
        [self.fieldLabels addObject:@"字段"];
        [self.draftTexts addObject:@""];
        [self.validationErrors addObject:@""];
        [self.editorKinds addObject:@1];
        [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:index actionKind:0]];
    }
    while (self.fieldLabels.count > fieldCount) {
        [self.fieldLabels removeLastObject]; [self.draftTexts removeLastObject];
        [self.validationErrors removeLastObject]; [self.editorKinds removeLastObject];
        [self.accessibilityActions removeLastObject];
    }
    [self rebuildAccessibilityActions];
    [self setNeedsDisplay:YES];
}

- (void)rebuildAccessibilityActions {
    [self.accessibilityActions removeAllObjects];
    for (uint32_t index = 0; index < self.fieldCount; index++) {
        [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:index actionKind:0]];
    }
    [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:0 actionKind:2]];
    [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:0 actionKind:3]];
    if (self.collectionEnabled) {
        for (uint32_t index = 0; index < self.collectionRowCount; index++) {
            [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:index actionKind:4]];
        }
        for (uint32_t kind = 5; kind <= 18; kind++) {
            [self.accessibilityActions addObject:[[CJGuiInternalSharedEditingFormAccessibilityAction alloc] initWithOverlay:self fieldIndex:0 actionKind:kind]];
        }
    }
}

- (void)setCollectionEnabled:(BOOL)enabled visibleRecordCount:(uint32_t)visibleRecordCount {
    self.collectionEnabled = enabled;
    self.collectionRowCount = enabled ? visibleRecordCount : 0;
    while (self.collectionTitles.count < self.collectionRowCount) [self.collectionTitles addObject:@"未命名记录"];
    while (self.collectionTitles.count > self.collectionRowCount) [self.collectionTitles removeLastObject];
    self.collectionSelectedRow = UINT32_MAX;
    self.collectionViewportStart = 0;
    self.collectionTotalCount = 0;
    [self rebuildAccessibilityActions];
    [self setNeedsDisplay:YES];
}

- (void)setCollectionRowAtIndex:(uint32_t)index title:(NSString *)title selected:(BOOL)selected viewportStart:(uint32_t)viewportStart totalRecordCount:(uint32_t)totalRecordCount {
    if (!self.collectionEnabled || index >= self.collectionRowCount) return;
    if (index == 0) self.collectionSelectedRow = UINT32_MAX;
    self.collectionTitles[index] = title ?: @"未命名记录";
    self.collectionViewportStart = viewportStart;
    self.collectionTotalCount = totalRecordCount;
    if (selected) self.collectionSelectedRow = index;
    [self setNeedsDisplay:YES];
}

- (void)setCollectionFilter:(NSString *)filterText {
    NSString *next = filterText ?: @"";
    if ([self.collectionFilterText isEqualToString:next]) return;
    self.collectionFilterText = next;
    if (self.activeTextFieldIndex == -2) {
        BOOL wasApplying = self.applyingProjection;
        self.applyingProjection = YES;
        self.inputProxy.string = next;
        self.inputProxy.selectedRange = CjguiComposedSelection(next, next.length, next.length);
        self.applyingProjection = wasApplying;
    }
    [self setNeedsDisplay:YES];
}

- (NSRect)fieldRectAtIndex:(uint32_t)index {
    CGFloat origin = self.collectionEnabled ? 430.0 : 180.0;
    CGFloat width = MAX(80.0, self.bounds.size.width - origin - 22.0);
    return NSMakeRect(origin, 61.0 + (CGFloat)index * 76.0, width, 28.0);
}
- (CGFloat)bottom { return 64.0 + (CGFloat)self.fieldCount * 76.0; }
- (NSRect)applyRect { return NSMakeRect(self.collectionEnabled ? 270.0 : 22.0, [self bottom] + 32.0, 110.0, 30.0); }
- (NSRect)cancelRect { return NSMakeRect(self.collectionEnabled ? 390.0 : 142.0, [self bottom] + 32.0, 120.0, 30.0); }
- (NSRect)collectionRowRectAtIndex:(uint32_t)index { return NSMakeRect(14.0, 120.0 + (CGFloat)index * 36.0, 236.0, 30.0); }
- (NSRect)collectionFilterRect { return NSMakeRect(14.0, 48.0, 236.0, 26.0); }
- (NSRect)collectionCreateRect { return NSMakeRect(14.0, 82.0, 72.0, 26.0); }
- (NSRect)collectionCopyRect { return NSMakeRect(94.0, 82.0, 72.0, 26.0); }
- (NSRect)collectionDeleteRect { return NSMakeRect(174.0, 82.0, 72.0, 26.0); }
- (NSRect)collectionPreviousRect { return NSMakeRect(14.0, MAX(390.0, self.bounds.size.height - 128.0), 52.0, 26.0); }
- (NSRect)collectionNextRect { return NSMakeRect(74.0, MAX(390.0, self.bounds.size.height - 128.0), 52.0, 26.0); }
- (NSRect)collectionUndoRect { return NSMakeRect(134.0, MAX(390.0, self.bounds.size.height - 128.0), 52.0, 26.0); }
- (NSRect)collectionRedoRect { return NSMakeRect(194.0, MAX(390.0, self.bounds.size.height - 128.0), 52.0, 26.0); }
- (NSRect)collectionSaveRect { return NSMakeRect(14.0, MAX(424.0, self.bounds.size.height - 94.0), 66.0, 26.0); }
- (NSRect)collectionSaveAsRect { return NSMakeRect(88.0, MAX(424.0, self.bounds.size.height - 94.0), 66.0, 26.0); }
- (NSRect)collectionOpenRect { return NSMakeRect(162.0, MAX(424.0, self.bounds.size.height - 94.0), 66.0, 26.0); }
- (NSRect)collectionNewRect { return NSMakeRect(14.0, MAX(458.0, self.bounds.size.height - 60.0), 66.0, 26.0); }
- (NSRect)collectionDiscardRect { return NSMakeRect(88.0, MAX(458.0, self.bounds.size.height - 60.0), 66.0, 26.0); }
- (NSRect)collectionCloseRect { return NSMakeRect(162.0, MAX(458.0, self.bounds.size.height - 60.0), 66.0, 26.0); }
- (NSString *)labelAtIndex:(uint32_t)index { return index < self.fieldLabels.count ? self.fieldLabels[index] : @"字段"; }
- (NSString *)draftAtIndex:(uint32_t)index { return index < self.draftTexts.count ? self.draftTexts[index] : @""; }
- (uint32_t)editorKindAtIndex:(uint32_t)index { return index < self.editorKinds.count ? self.editorKinds[index].unsignedIntValue : 1; }

- (void)setFieldAtIndex:(uint32_t)index label:(NSString *)label draftText:(NSString *)draftText
                   error:(NSString *)error editorKind:(uint32_t)editorKind focused:(BOOL)focused
          selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd {
    if (index >= self.fieldCount) return;
    self.applyingProjection = YES;
    self.fieldLabels[index] = label ?: @"字段";
    self.draftTexts[index] = draftText ?: @"";
    self.validationErrors[index] = error ?: @"";
    self.editorKinds[index] = @(editorKind);
    if (focused && editorKind != 3) {
        [self focusTextFieldAtIndex:index
                           selection:CjguiComposedSelection(self.draftTexts[index], selectionStart, selectionEnd)
                        enqueueFocus:NO];
    } else if (self.activeTextFieldIndex == (NSInteger)index && editorKind == 3) {
        self.activeTextFieldIndex = NSNotFound;
    }
    self.applyingProjection = NO;
    [self setNeedsDisplay:YES];
}

- (void)setStatus:(NSString *)status { self.statusText = status ?: @""; [self setNeedsDisplay:YES]; }

- (void)chooseOpenFile {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"打开规则集";
    panel.allowedFileTypes = @[ @"cjgui-rules" ];
    if ([panel runModal] == NSModalResponseOK && panel.URL.path.length > 0) {
        [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_OPEN index:0 text:panel.URL.path selection:NSMakeRange(0, 0)];
    }
}

- (void)chooseSaveAsFile {
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.prompt = @"另存为";
    panel.nameFieldStringValue = @"规则集.cjgui-rules";
    panel.allowedFileTypes = @[ @"cjgui-rules" ];
    if ([panel runModal] == NSModalResponseOK && panel.URL.path.length > 0) {
        [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SAVE_AS index:0 text:panel.URL.path selection:NSMakeRange(0, 0)];
    }
}

- (void)queue:(uint32_t)kind index:(uint32_t)index text:(NSString *)text selection:(NSRange)selection {
    if (!self.session || self.applyingProjection) return;
    if (!CjguiEnqueueInteraction(self.session, kind, index, text,
                                 (uint32_t)MIN(selection.location, UINT32_MAX),
                                 (uint32_t)MIN(NSMaxRange(selection), UINT32_MAX))) {
        self.inputNotice = @"输入队列已满；未接收的输入请重试";
        [self setNeedsDisplay:YES];
    }
}

- (void)focusTextFieldAtIndex:(uint32_t)index selection:(NSRange)selection enqueueFocus:(BOOL)enqueueFocus {
    if (index >= self.fieldCount || [self editorKindAtIndex:index] == 3) return;
    self.activeTextFieldIndex = index;
    NSString *draft = [self draftAtIndex:index];
    NSRange clamped = CjguiComposedSelection(draft, selection.location, NSMaxRange(selection));
    BOOL wasApplying = self.applyingProjection;
    self.applyingProjection = YES;
    if (![self.inputProxy.string isEqualToString:draft]) self.inputProxy.string = draft;
    [self.window makeFirstResponder:self.inputProxy];
    self.inputProxy.selectedRange = clamped;
    self.applyingProjection = wasApplying;
    if (enqueueFocus) [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_FOCUS index:index text:draft selection:clamped];
    [self setNeedsDisplay:YES];
}

- (void)focusCollectionFilterEnqueue:(BOOL)enqueue {
    if (!self.collectionEnabled) return;
    self.activeTextFieldIndex = -2;
    BOOL wasApplying = self.applyingProjection;
    self.applyingProjection = YES;
    self.inputProxy.string = self.collectionFilterText ?: @"";
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, self.inputProxy.string.length, self.inputProxy.string.length);
    [self.window makeFirstResponder:self.inputProxy];
    self.applyingProjection = wasApplying;
    if (enqueue) [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_FILTER_CHANGED index:0 text:self.inputProxy.string selection:self.inputProxy.selectedRange];
    [self setNeedsDisplay:YES];
}

- (void)toggleBooleanAtIndex:(uint32_t)index {
    if (index >= self.fieldCount || [self editorKindAtIndex:index] != 3) return;
    NSString *next = [[self draftAtIndex:index] isEqualToString:@"true"] ? @"false" : @"true";
    [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_BOOLEAN_CHANGED index:index text:next selection:NSMakeRange(0, 0)];
}

- (void)accessibilitySetText:(NSString *)text atIndex:(uint32_t)index {
    if (index >= self.fieldCount || [self editorKindAtIndex:index] == 3) return;
    [self focusTextFieldAtIndex:index selection:NSMakeRange(text.length, 0) enqueueFocus:YES];
    self.applyingProjection = YES;
    self.inputProxy.string = text ?: @"";
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, self.inputProxy.string.length, self.inputProxy.string.length);
    self.applyingProjection = NO;
    [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_TEXT_CHANGED index:index text:self.inputProxy.string selection:self.inputProxy.selectedRange];
}

- (void)accessibilitySetCollectionFilter:(NSString *)filterText {
    [self focusCollectionFilterEnqueue:NO];
    self.applyingProjection = YES;
    self.inputProxy.string = filterText ?: @"";
    self.inputProxy.selectedRange = CjguiComposedSelection(self.inputProxy.string, self.inputProxy.string.length, self.inputProxy.string.length);
    self.applyingProjection = NO;
    [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_FILTER_CHANGED index:0 text:self.inputProxy.string selection:self.inputProxy.selectedRange];
}

- (void)textDidChange:(NSNotification *)notification {
    (void)notification;
    if (self.applyingProjection || self.activeTextFieldIndex == NSNotFound || self.inputProxy.hasMarkedText) return;
    NSRange selection = CjguiComposedSelection(self.inputProxy.string, self.inputProxy.selectedRange.location, NSMaxRange(self.inputProxy.selectedRange));
    if (self.activeTextFieldIndex == -2) {
        [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_FILTER_CHANGED index:0 text:self.inputProxy.string selection:selection];
        return;
    }
    [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_TEXT_CHANGED index:(uint32_t)self.activeTextFieldIndex text:self.inputProxy.string selection:selection];
}

- (void)inputProxySelectionDidChange:(NSNotification *)notification {
    (void)notification;
    if (self.applyingProjection || self.activeTextFieldIndex == NSNotFound || self.inputProxy.hasMarkedText) return;
    NSRange selection = CjguiComposedSelection(self.inputProxy.string, self.inputProxy.selectedRange.location, NSMaxRange(self.inputProxy.selectedRange));
    if (self.activeTextFieldIndex == -2) {
        [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_FILTER_CHANGED index:0 text:self.inputProxy.string selection:selection];
        return;
    }
    [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_TEXT_CHANGED index:(uint32_t)self.activeTextFieldIndex text:self.inputProxy.string selection:selection];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.collectionEnabled) {
        if (NSPointInRect(point, [self collectionFilterRect])) { [self focusCollectionFilterEnqueue:YES]; return; }
        if (NSPointInRect(point, [self collectionCreateRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CREATE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionCopyRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_COPY index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionDeleteRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DELETE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionPreviousRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_PREVIOUS_PAGE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionNextRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEXT_PAGE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionUndoRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_UNDO index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionRedoRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_REDO index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionSaveRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SAVE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionSaveAsRect])) { [self chooseSaveAsFile]; return; }
        if (NSPointInRect(point, [self collectionOpenRect])) { [self chooseOpenFile]; return; }
        if (NSPointInRect(point, [self collectionNewRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEW index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionDiscardRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DISCARD index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        if (NSPointInRect(point, [self collectionCloseRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CLOSE index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
        for (uint32_t index = 0; index < self.collectionRowCount; index++) {
            if (NSPointInRect(point, [self collectionRowRectAtIndex:index])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SELECT index:index text:@"" selection:NSMakeRange(0, 0)]; return; }
        }
    }
    if (NSPointInRect(point, [self applyRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_APPLY index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
    if (NSPointInRect(point, [self cancelRect])) { [self queue:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_CANCEL index:0 text:@"" selection:NSMakeRange(0, 0)]; return; }
    for (uint32_t index = 0; index < self.fieldCount; index++) {
        if (!NSPointInRect(point, [self fieldRectAtIndex:index])) continue;
        if ([self editorKindAtIndex:index] == 3) [self toggleBooleanAtIndex:index];
        else [self focusTextFieldAtIndex:index selection:NSMakeRange(0, 0) enqueueFocus:YES];
        return;
    }
}

- (void)scrollWheel:(NSEvent *)event {
    if (!self.collectionEnabled || event.scrollingDeltaY == 0.0) { [super scrollWheel:event]; return; }
    uint32_t kind = event.scrollingDeltaY < 0.0 ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEXT_PAGE : CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_PREVIOUS_PAGE;
    [self queue:kind index:0 text:@"" selection:NSMakeRange(0, 0)];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor colorWithCalibratedWhite:0.97 alpha:0.96] setFill];
    NSRectFill(self.bounds);
    NSDictionary *heading = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:19.0], NSForegroundColorAttributeName: NSColor.labelColor };
    CGFloat detailOrigin = self.collectionEnabled ? 270.0 : 22.0;
    [self.collectionEnabled ? @"CJGUI collection editor" : @"CJGUI shared editing form" drawAtPoint:NSMakePoint(detailOrigin, 18.0) withAttributes:heading];
    [@"编辑草稿后应用；输入、选区和校验状态由仓颉领域统一拥有。" drawAtPoint:NSMakePoint(detailOrigin, 43.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:12.0], NSForegroundColorAttributeName: NSColor.secondaryLabelColor }];
    if (self.collectionEnabled) {
        NSDictionary *small = @{ NSFontAttributeName: [NSFont systemFontOfSize:12.0], NSForegroundColorAttributeName: NSColor.secondaryLabelColor };
        [@"记录" drawAtPoint:NSMakePoint(14.0, 18.0) withAttributes:heading];
        NSString *count = [NSString stringWithFormat:@"共 %u 条 · 第 %u 页", self.collectionTotalCount, self.collectionViewportStart / MAX(1u, self.collectionRowCount) + 1];
        [count drawAtPoint:NSMakePoint(14.0, 32.0) withAttributes:small];
        NSRect filterRect = [self collectionFilterRect];
        [[NSColor textBackgroundColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:filterRect xRadius:5.0 yRadius:5.0] fill];
        [NSColor.separatorColor setStroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(filterRect, 0.5, 0.5) xRadius:5.0 yRadius:5.0] stroke];
        NSString *filterLabel = self.collectionFilterText.length > 0
            ? [NSString stringWithFormat:@"筛选：%@", self.collectionFilterText] : @"筛选记录";
        [filterLabel drawInRect:NSInsetRect(filterRect, 7.0, 6.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:12.0], NSForegroundColorAttributeName: self.collectionFilterText.length > 0 ? NSColor.labelColor : NSColor.placeholderTextColor }];
        for (NSArray *button in @[ @[@"新增", [NSValue valueWithRect:[self collectionCreateRect]]], @[@"复制", [NSValue valueWithRect:[self collectionCopyRect]]], @[@"删除", [NSValue valueWithRect:[self collectionDeleteRect]]], @[@"上一页", [NSValue valueWithRect:[self collectionPreviousRect]]], @[@"下一页", [NSValue valueWithRect:[self collectionNextRect]]], @[@"撤销", [NSValue valueWithRect:[self collectionUndoRect]]], @[@"重做", [NSValue valueWithRect:[self collectionRedoRect]]], @[@"保存", [NSValue valueWithRect:[self collectionSaveRect]]], @[@"另存为", [NSValue valueWithRect:[self collectionSaveAsRect]]], @[@"打开", [NSValue valueWithRect:[self collectionOpenRect]]], @[@"新建", [NSValue valueWithRect:[self collectionNewRect]]], @[@"放弃", [NSValue valueWithRect:[self collectionDiscardRect]]], @[@"关闭", [NSValue valueWithRect:[self collectionCloseRect]]] ]) {
            NSRect rect = [button[1] rectValue];
            [[NSColor controlBackgroundColor] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:5.0 yRadius:5.0] fill];
            [NSColor.separatorColor setStroke];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5) xRadius:5.0 yRadius:5.0] stroke];
            [button[0] drawInRect:NSInsetRect(rect, 6.0, 6.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium], NSForegroundColorAttributeName: NSColor.labelColor }];
        }
        for (uint32_t index = 0; index < self.collectionRowCount; index++) {
            NSRect row = [self collectionRowRectAtIndex:index];
            BOOL selected = self.collectionSelectedRow == index;
            [(selected ? NSColor.selectedContentBackgroundColor : NSColor.controlBackgroundColor) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:row xRadius:5.0 yRadius:5.0] fill];
            [self.collectionTitles[index] drawInRect:NSInsetRect(row, 8.0, 7.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:13.0], NSForegroundColorAttributeName: selected ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor }];
        }
        [NSColor.separatorColor setStroke];
        [NSBezierPath strokeLineFromPoint:NSMakePoint(260.0, 14.0) toPoint:NSMakePoint(260.0, self.bounds.size.height - 14.0)];
    }
    for (uint32_t index = 0; index < self.fieldCount; index++) {
        CGFloat top = 64.0 + (CGFloat)index * 76.0;
        NSString *label = [self labelAtIndex:index];
        [label drawInRect:NSMakeRect(detailOrigin, top, self.collectionEnabled ? 145.0 : 150.0, 20.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:14.0 weight:NSFontWeightMedium], NSForegroundColorAttributeName: NSColor.labelColor }];
        NSRect rect = [self fieldRectAtIndex:index];
        BOOL focused = self.activeTextFieldIndex == (NSInteger)index;
        [[NSColor controlBackgroundColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:5.0 yRadius:5.0] fill];
        [(focused ? NSColor.keyboardFocusIndicatorColor : NSColor.separatorColor) setStroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5) xRadius:5.0 yRadius:5.0] stroke];
        if ([self editorKindAtIndex:index] == 3) {
            BOOL enabled = [[self draftAtIndex:index] isEqualToString:@"true"];
            NSString *check = enabled ? @"☑" : @"☐";
            [check drawAtPoint:NSMakePoint(rect.origin.x + 8.0, rect.origin.y + 5.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:16.0], NSForegroundColorAttributeName: NSColor.labelColor }];
            [label drawAtPoint:NSMakePoint(rect.origin.x + 31.0, rect.origin.y + 7.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:13.0], NSForegroundColorAttributeName: NSColor.labelColor }];
        } else {
            [[self draftAtIndex:index] drawInRect:NSInsetRect(rect, 8.0, 5.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:14.0], NSForegroundColorAttributeName: NSColor.labelColor }];
        }
        NSString *error = self.validationErrors[index];
        if (error.length > 0) [error drawAtPoint:NSMakePoint(rect.origin.x, top + 27.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:11.0], NSForegroundColorAttributeName: NSColor.systemRedColor }];
    }
    NSString *status = self.inputNotice.length > 0 ? self.inputNotice : self.statusText;
    [status drawInRect:NSMakeRect(22.0, [self bottom] + 5.0, MAX(0.0, self.bounds.size.width - 44.0), 18.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:12.0], NSForegroundColorAttributeName: self.inputNotice.length > 0 ? NSColor.systemRedColor : NSColor.secondaryLabelColor }];
    for (NSArray *button in @[ @[@"应用草稿", [NSValue valueWithRect:[self applyRect]]], @[@"取消并重载", [NSValue valueWithRect:[self cancelRect]]] ]) {
        NSRect rect = [button[1] rectValue];
        [[NSColor controlAccentColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:6.0 yRadius:6.0] fill];
        [button[0] drawInRect:NSInsetRect(rect, 10.0, 7.0) withAttributes:@{ NSFontAttributeName: [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium], NSForegroundColorAttributeName: NSColor.alternateSelectedControlTextColor }];
    }
}

@end
