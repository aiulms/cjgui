// Native accessibility wrappers for accepted controls and scroll areas.

@implementation CJGuiInternalComposableAccessibilityAction
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay node:(CJGuiInternalComposableSceneNode *)node {    self = [super init]; if (!self) return nil; self.overlay = overlay; self.node = node;
    self.semanticChildren = [NSMutableArray array];
    return self;
}
- (CJGuiInternalComposableSceneNode *)currentNode {
    // Once published, a retired wrapper may never acquire a later node that
    // happens to reuse its numeric id or projection version.
    if (self.identityKey.length > 0 && self.overlay.accessibilityActionsByIdentity[self.identityKey] != self) return nil;
    return [self.overlay accessibilityLiveNodeForNode:self.node];
}
- (id)accessibilityParent { return [self currentNode] ? (self.semanticParent ?: self.overlay) : nil; }
- (NSArray<id> *)accessibilityChildren { return [self currentNode] ? [self.semanticChildren copy] : @[]; }
- (id)accessibilityWindow { return [self currentNode] ? self.overlay.window : nil; }
- (id)accessibilityTopLevelUIElement { return [self currentNode] ? self.overlay.window : nil; }
- (BOOL)isAccessibilityElement { return [self currentNode] != nil; }
- (NSAccessibilityRole)accessibilityRole {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    uint32_t kind = node ? node.node.nodeKind : 0;
    uint32_t semanticRole = node ? node.node.semanticRole : 0;
    if (semanticRole == 1) return NSAccessibilityTabGroupRole;
    if (semanticRole == 2) return NSAccessibilityRadioButtonRole;
    if (semanticRole == 3) return NSAccessibilityScrollAreaRole;
    if (semanticRole == 4) return NSAccessibilityOutlineRole;
    if (semanticRole == 5) return NSAccessibilityRowRole;
    if (semanticRole == 6) return NSAccessibilityButtonRole;
    if (semanticRole == 7) return NSAccessibilityCheckBoxRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) return NSAccessibilityStaticTextRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) return NSAccessibilityButtonRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) return NSAccessibilityCheckBoxRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER) return NSAccessibilitySliderRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TABS) return NSAccessibilityTabGroupRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) return NSAccessibilityRadioButtonRole;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA) return NSAccessibilityScrollAreaRole;
    // AppKit's own split: NSTextField is a single-line `AXTextField`, NSTextView is an `AXTextArea`.
    // A multi-line text input is the second kind. Answering `AXTextField` for the document body told
    // assistive tech (and the acceptance probe that asks the application for its focused element)
    // that the editor was a one-line field.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return NSAccessibilityTextAreaRole;
    if (CjguiComposableNodeIsTextInput(kind)) return NSAccessibilityTextFieldRole;
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node ? (node.semanticLabel.length > 0 ? node.semanticLabel :
        (node.label.length > 0 ? node.label : node.value)) : @"";
}
- (NSString *)accessibilityHelp {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node.semanticHelp.length > 0 ? node.semanticHelp : nil;
}
- (NSString *)accessibilityTitle {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.label.length > 0 ? node.label : nil;
}
- (NSString *)accessibilityIdentifier {
    // The accepted public semantic identity is the exact address of this
    // instance. A driver or assistant targets one node by its stable id instead
    // of guessing from the rendered caption, which two rows may share.
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node.semanticId.length > 0 ? node.semanticId : nil;
}
- (id)accessibilityValue {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return nil;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        return @([node.value isEqualToString:@"true"]);
    }
    // A checkable command button reports its accepted checked bit as the
    // standard AX value. VoiceOver reads it as checked/unchecked; the mark in
    // the visible caption is never parsed back into state.
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        node.node.semanticRole == 7) {
        return @((node.node.semanticState & 16u) != 0);
    }
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) {
        return @(node.node.tabSelected != 0);
    }
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER) return @(node.value.longLongValue);
    return CjguiComposableNodeIsTextInput(node.node.nodeKind) ? [self.overlay accessibilityCurrentTextForNode:node] : node.value;
}
- (id)accessibilityMinValue {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER
        ? @(node.node.pointerControlMinimum) : nil;
}
- (id)accessibilityMaxValue {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER
        ? @(node.node.pointerControlMaximum) : nil;
}
- (BOOL)isAccessibilitySelected {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NO;
    if (node.node.semanticRole == 5) return (node.node.semanticState & 1u) != 0;
    return node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE && node.node.tabSelected != 0;
}
// AppKit derives advertised actions and writability from protocol selectors,
// even when the legacy action/attribute methods below return narrower lists.
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NO;
    uint32_t kind = node.node.nodeKind;
    BOOL actionable = [self.overlay accessibilityNodeIsActionable:node];
    if (selector == @selector(setAccessibilityValue:))
        return actionable && (CjguiComposableNodeIsTextInput(kind) ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT);
    if (selector == @selector(accessibilityPerformIncrement) || selector == @selector(accessibilityPerformDecrement))
        return actionable && kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER;
    if (selector == @selector(accessibilityPerformPress))
        return actionable && (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC);
    if (selector == @selector(setAccessibilityFocused:))
        return node.node.isInteractive && [self.overlay accessibilityNodeIsInCurrentScope:node] &&
            (CjguiComposableNodeIsTextInput(kind) || kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA || actionable);
    if (selector == @selector(setAccessibilitySelectedTextRange:))
        return CjguiComposableNodeIsTextInput(kind) && node.node.isInteractive &&
            [self.overlay accessibilityNodeIsInCurrentScope:node];
    return [super isAccessibilitySelectorAllowed:selector];
}

- (BOOL)accessibilityIsAttributeSettable:(NSAccessibilityAttributeName)attribute {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NO;
    uint32_t kind = node.node.nodeKind;
    if ([attribute isEqualToString:NSAccessibilitySelectedTextRangeAttribute]) {
        return CjguiComposableNodeIsTextInput(kind) && node.node.isInteractive != 0 &&
            [self.overlay accessibilityNodeIsInCurrentScope:node];
    }
    if (![attribute isEqualToString:NSAccessibilityValueAttribute]) return NO;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) return [self.overlay accessibilityNodeIsActionable:node];
    return CjguiComposableNodeIsTextInput(kind) && [self.overlay accessibilityNodeIsActionable:node];
}

- (BOOL)accessibilityIsEnabled {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NO;
    // The accepted disabled fact (semanticState bit 8) wins over pointer
    // capability for EVERY kind. A generated action/field keeps isInteractive
    // even when the owner marks it unavailable, so deriving enabled from
    // isInteractive alone advertised a visually disabled control as operable.
    if ((node.node.semanticState & 8u) != 0) return NO;
    if (node.node.semanticRole == 5) return YES;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) return node.node.isInteractive != 0;
    return (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TABS ||
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
        node.node.semanticRole == 4 || node.node.isInteractive != 0);
}
- (BOOL)isAccessibilityEnabled {
    // AppKit accessibility clients query this legacy selector when deciding
    // whether an exposed self-drawn element can receive an action.
    return [self accessibilityIsEnabled];
}
- (BOOL)accessibilityIsEditable {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && CjguiComposableNodeIsTextInput(node.node.nodeKind) && [self.overlay accessibilityNodeIsActionable:node];
}
- (NSArray<NSAccessibilityActionName> *)accessibilityActionNames {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return @[];
    if (![self.overlay accessibilityNodeIsActionable:node]) return @[];
    uint32_t kind = node.node.nodeKind;
    // A tab TITLE and a vector graphic are pressable exactly like a button: the
    // press enqueues the generic ACTIVATE interaction and Cangjie resolves it
    // against the accepted state. An action that can be performed but is never
    // ADVERTISED is invisible to an accessibility client, so this list and
    // accessibilityPerformPressForNode must agree.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER)
        return @[ NSAccessibilityIncrementAction, NSAccessibilityDecrementAction ];
    return (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE)
        ? @[ NSAccessibilityPressAction ] : @[];
}
- (NSRect)accessibilityFrame {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node ? NSAccessibilityFrameInView(self.overlay,
        NSIntersectionRect(CjguiComposableRect(node, self.overlay), CjguiComposableClipBounds(node))) : NSZeroRect;
}
- (NSPoint)accessibilityPosition { return [self accessibilityFrame].origin; }
- (NSSize)accessibilitySize { return [self accessibilityFrame].size; }
- (NSRect)accessibilityFrameInParentSpace {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NSZeroRect;
    NSRect rect = NSIntersectionRect(CjguiComposableRect(node, self.overlay), CjguiComposableClipBounds(node));
    CJGuiInternalComposableSceneNode *parent = [self.semanticParent currentNode];
    if (parent) {
        NSRect parentRect = CjguiComposableRect(parent, self.overlay);
        rect.origin.x -= parentRect.origin.x;
        rect.origin.y -= parentRect.origin.y;
    }
    return rect;
}
- (BOOL)accessibilityFocused { return [self.overlay accessibilityNodeIsFocused:[self currentNode]]; }
- (BOOL)isAccessibilityFocused { return [self accessibilityFocused]; }
- (void)setAccessibilityFocused:(BOOL)focused { [self accessibilitySetFocused:focused]; }
- (void)accessibilitySetFocused:(BOOL)focused {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!focused || !node || ![self.overlay accessibilityNodeIsInCurrentScope:node]) return;
    if ((CjguiComposableNodeIsTextInput(node.node.nodeKind) ||
         node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA) && node.node.isInteractive != 0) {
        [self.overlay focusNode:node enqueue:YES];
    } else if ([self.overlay accessibilityNodeIsActionable:node]) {
        [self.overlay focusNode:node enqueue:YES];
    }
}
- (NSRange)accessibilitySelectedTextRange {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node || !CjguiComposableNodeIsTextInput(node.node.nodeKind) || ![self.overlay accessibilityNodeIsFocused:node]) {
        return NSMakeRange(NSNotFound, 0);
    }
    return self.overlay.inputProxy.selectedRange;
}
- (void)accessibilitySetSelectedTextRange:(NSValue *)value {
    if (![value respondsToSelector:@selector(rangeValue)]) return;
    [self.overlay accessibilitySetSelectedTextRange:value.rangeValue forNode:[self currentNode]];
}
- (void)setAccessibilitySelectedTextRange:(NSRange)range {
    [self.overlay accessibilitySetSelectedTextRange:range forNode:[self currentNode]];
}
- (NSString *)accessibilitySelectedText {
    id value = [self accessibilityValue];
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *text = value;
    NSRange selection = [self accessibilitySelectedTextRange];
    if (!text || selection.location == NSNotFound || NSMaxRange(selection) > text.length) return @"";
    return [text substringWithRange:selection];
}
- (NSRange)accessibilityVisibleCharacterRange {
    id value = [self accessibilityValue];
    return NSMakeRange(0, [value isKindOfClass:NSString.class] ? [value length] : 0);
}
- (NSInteger)accessibilityNumberOfCharacters { return [self accessibilityVisibleCharacterRange].length; }
- (BOOL)accessibilityPerformPress { return [self.overlay accessibilityPerformPressForNode:[self currentNode]]; }
- (BOOL)accessibilityPerformIncrement {
    return [self.overlay accessibilityAdjustSliderForNode:[self currentNode] increment:YES];
}
- (BOOL)accessibilityPerformDecrement {
    return [self.overlay accessibilityAdjustSliderForNode:[self currentNode] increment:NO];
}
- (void)accessibilityPerformAction:(NSAccessibilityActionName)action {
    if ([action isEqualToString:NSAccessibilityPressAction]) [self accessibilityPerformPress];
    else if ([action isEqualToString:NSAccessibilityIncrementAction]) [self accessibilityPerformIncrement];
    else if ([action isEqualToString:NSAccessibilityDecrementAction]) [self accessibilityPerformDecrement];
}
- (void)accessibilitySetValue:(id)value {
    [self.overlay accessibilitySetValue:value forNode:[self currentNode]];
}
// AppKit's NSAccessibility protocol calls setAccessibilityValue:, not the
// legacy-named helper above. The inherited NSAccessibilityElement setter
// merely stores an unrelated AX value and never reaches the accepted FIFO.
- (void)setAccessibilityValue:(id)value { [self accessibilitySetValue:value]; }
@end

@interface CJGuiInternalComposableAccessibilityTextAction : CJGuiInternalComposableAccessibilityAction
@end

@implementation CJGuiInternalComposableAccessibilityTextAction
- (NSString *)accessibilityStringForRange:(NSRange)range {
    id value = [self accessibilityValue];
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = value;
    if (range.location > text.length || range.length > text.length - range.location) return nil;
    return [text substringWithRange:range];
}
- (NSAttributedString *)accessibilityAttributedStringForRange:(NSRange)range {
    NSString *text = [self accessibilityStringForRange:range];
    return text ? [[NSAttributedString alloc] initWithString:text] : nil;
}
@end

// A flipped document makes accepted offset 0 the top of the content.
@interface CJGuiInternalComposableAccessibilityScrollDocument : NSView
@end
@implementation CJGuiInternalComposableAccessibilityScrollDocument
- (BOOL)isFlipped { return YES; }
@end

@implementation CJGuiInternalComposableAccessibilityScrollAreaView
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay
                           node:(CJGuiInternalComposableSceneNode *)node {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    self.overlay = overlay;
    self.node = node;
    self.semanticChildren = [NSMutableArray array];
    self.drawsBackground = NO;
    self.borderType = NSNoBorder;
    self.hasVerticalScroller = YES;
    self.autohidesScrollers = YES;
    self.scrollerStyle = NSScrollerStyleOverlay;
    self.horizontalScrollElasticity = NSScrollElasticityNone;
    self.verticalScrollElasticity = NSScrollElasticityNone;
    CJGuiInternalComposableAccessibilityProxyScroller *scroller =
        [[CJGuiInternalComposableAccessibilityProxyScroller alloc] initWithFrame:NSZeroRect];
    scroller.area = self;
    scroller.alphaValue = 0.0;
    self.verticalScroller = scroller;
    self.acceptedDocumentView =
        [[CJGuiInternalComposableAccessibilityScrollDocument alloc] initWithFrame:NSZeroRect];
    self.documentView = self.acceptedDocumentView;
    self.contentView.postsBoundsChangedNotifications = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(proxyBoundsDidChange:)
        name:NSViewBoundsDidChangeNotification object:self.contentView];
    return self;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
- (CJGuiInternalComposableSceneNode *)currentNode {
    if (self.identityKey.length > 0 && self.overlay.accessibilityActionsByIdentity[self.identityKey] != self) return nil;
    return [self.overlay accessibilityLiveNodeForNode:self.node];
}
// Mouse input belongs to the self-drawn canvas underneath; the proxy exists
// only as the platform scroll surface.
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (NSAccessibilityRole)accessibilityRole {
    return [self currentNode] ? NSAccessibilityScrollAreaRole : NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node ? (node.semanticLabel.length > 0 ? node.semanticLabel :
        (node.label.length > 0 ? node.label : node.value)) : @"";
}
- (NSString *)accessibilityIdentifier {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node.semanticId.length > 0 ? node.semanticId : nil;
}
- (id)accessibilityParent { return [self currentNode] ? (self.semanticParent ?: self.overlay) : nil; }
- (NSArray *)accessibilityContents { return [self currentNode] ? [self.semanticChildren copy] : @[]; }
- (NSArray *)accessibilityChildren {
    NSMutableArray *children = [NSMutableArray arrayWithArray:[self accessibilityContents]];
    if ([self currentNode] && self.verticalScroller) [children addObject:self.verticalScroller];
    return children;
}
- (NSArray *)accessibilityChildrenInNavigationOrder { return [self accessibilityChildren]; }
- (BOOL)isAccessibilityElement { return [self currentNode] != nil; }
- (BOOL)isAccessibilityEnabled { return [self currentNode] != nil; }
- (BOOL)accessibilityIsEnabled { return [self currentNode] != nil; }
- (BOOL)accessibilityFocused { return [self.overlay accessibilityNodeIsFocused:[self currentNode]]; }
- (BOOL)isAccessibilityFocused { return [self accessibilityFocused]; }
- (void)setAccessibilityFocused:(BOOL)focused { [self accessibilitySetFocused:focused]; }
- (void)accessibilitySetFocused:(BOOL)focused {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!focused || !node || node.node.isInteractive == 0 ||
        ![self.overlay accessibilityNodeIsInCurrentScope:node]) return;
    [self.overlay focusNode:node enqueue:YES];
}
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    if (selector == @selector(setAccessibilityFocused:)) {
        CJGuiInternalComposableSceneNode *node = [self currentNode];
        return node && node.node.isInteractive != 0 &&
            [self.overlay accessibilityNodeIsInCurrentScope:node];
    }
    return [super isAccessibilitySelectorAllowed:selector];
}
- (NSRect)accessibilityFrame {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node ? NSAccessibilityFrameInView(self.overlay,
        NSIntersectionRect(CjguiComposableRect(node, self.overlay), CjguiComposableClipBounds(node))) : NSZeroRect;
}
- (NSRect)accessibilityFrameInParentSpace {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node) return NSZeroRect;
    NSRect rect = NSIntersectionRect([self accessibilityFrame],
        NSAccessibilityFrameInView(self.overlay, CjguiComposableRect(node, self.overlay)));
    id parent = self.semanticParent;
    if (!parent || ![parent respondsToSelector:@selector(currentNode)]) return rect;
    CJGuiInternalComposableSceneNode *parentNode = [parent currentNode];
    if (!parentNode) return rect;
    NSRect parentRect = CjguiComposableRect(parentNode, self.overlay);
    rect.origin.x -= parentRect.origin.x;
    rect.origin.y -= parentRect.origin.y;
    return rect;
}
- (void)notifyScrollValueChanged {
    if (self.verticalScroller) {
        NSAccessibilityPostNotification(self.verticalScroller, NSAccessibilityValueChangedNotification);
    }
}
// Project the accepted viewport facts onto the native surface. This is the
// only writer of the proxy geometry; the Cangjie viewport stays authoritative.
- (void)cancelScrollGesture {
    self.scrollGestureActive = NO;
    ++self.scrollGestureGeneration;
    [self.contentView.layer removeAllAnimations];
}
- (void)syncAcceptedScrollFacts {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    // Losing scope/range/identity cancels immediately, even during a native
    // animation. Only a continuing admitted binding may defer synchronization.
    if (!node || ![self.overlay accessibilityScrollNodeIsAdmitted:node]) [self cancelScrollGesture];
    if (!node) return;
    // A native scroll animation (VoiceOver page scroll, scroller drag) owns the
    // clip position until it settles. Re-projecting the accepted offset during
    // the animation would cancel it mid-flight, so the projection resumes once
    // the gesture has been quiet for one settle interval.
    if (self.scrollGestureActive) return;
    self.syncingAcceptedScroll = YES;
    NSRect frame = CjguiComposableRect(node, self.overlay);
    if (!NSEqualRects(self.frame, frame)) self.frame = frame;
    CGFloat viewport = MAX(1.0, (CGFloat)node.node.scrollViewportExtent);
    CGFloat content = MAX(viewport, (CGFloat)node.node.scrollContentExtent);
    NSRect document = NSMakeRect(0, 0, MAX(1.0, NSWidth(frame)), content);
    if (!NSEqualRects(self.acceptedDocumentView.frame, document)) self.acceptedDocumentView.frame = document;
    CGFloat maximum = content - viewport;
    CGFloat offset = (CGFloat)(node.node.scrollOffset - node.node.scrollMinimum);
    offset = MAX(0.0, MIN(maximum, offset));
    if (fabs(self.lastProxyOffset - offset) > 0.01 ||
        fabs(self.contentView.bounds.origin.y - offset) > 0.01) {
        [self.contentView scrollToPoint:NSMakePoint(0, offset)];
        [self reflectScrolledClipView:self.contentView];
    }
    self.lastProxyOffset = offset;
    self.syncingAcceptedScroll = NO;
}
// A larger clip origin means the document moved toward its tail, which is the
// negative of the accepted wheel sign (positive deltaY = toward the head).
- (void)proxyBoundsDidChange:(NSNotification *)notification {
    (void)notification;
    if (self.syncingAcceptedScroll) return;
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node || ![self.overlay accessibilityScrollNodeIsAdmitted:node]) {
        [self syncAcceptedScrollFacts];
        return;
    }
    CGFloat offset = self.contentView.bounds.origin.y;
    CGFloat delta = offset - self.lastProxyOffset;
    if (!isfinite(offset) || !isfinite(delta) ||
        (delta != 0 && ![self.overlay accessibilityEnqueueScrollDelta:-delta forNode:node])) {
        // A refused FIFO write has not accepted any displacement. Cancel the
        // native transient and restore facts, rather than consuming the delta.
        [self cancelScrollGesture];
        [self syncAcceptedScrollFacts];
        return;
    }
    if (delta == 0) return;
    self.lastProxyOffset = offset;
    self.scrollGestureActive = YES;
    uint64_t generation = ++self.scrollGestureGeneration;
    __weak CJGuiInternalComposableAccessibilityScrollAreaView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(250 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        CJGuiInternalComposableAccessibilityScrollAreaView *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.scrollGestureGeneration != generation) return;
        strongSelf.scrollGestureActive = NO;
        [strongSelf syncAcceptedScrollFacts];
    });
}
@end

@implementation CJGuiInternalComposableAccessibilityProxyScroller
- (CJGuiInternalComposableSceneNode *)currentNode { return [self.area currentNode]; }
- (id)accessibilityValue {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    if (!node || node.node.scrollProjectionPresent == 0 || node.node.scrollRangePresent == 0) return nil;
    int64_t span = node.node.scrollMaximum - node.node.scrollMinimum;
    if (span <= 0) return nil;
    double fraction = (double)(node.node.scrollOffset - node.node.scrollMinimum) / (double)span;
    return @(MAX(0.0, MIN(1.0, fraction)));
}
- (void)accessibilitySetValue:(id)value {
    [self.area.overlay accessibilitySetScrollBarFraction:value forNode:[self currentNode]];
}
- (void)setAccessibilityValue:(id)value { [self accessibilitySetValue:value]; }
- (NSArray<NSAccessibilityActionName> *)accessibilityActionNames {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.node.scrollRangePresent != 0
        ? @[ NSAccessibilityIncrementAction, NSAccessibilityDecrementAction ] : @[];
}
- (BOOL)accessibilityPerformIncrement {
    return [self.area.overlay accessibilityScrollNodeByPage:[self currentNode] direction:1];
}
- (BOOL)accessibilityPerformDecrement {
    return [self.area.overlay accessibilityScrollNodeByPage:[self currentNode] direction:-1];
}
- (void)accessibilityPerformAction:(NSAccessibilityActionName)action {
    if ([action isEqualToString:NSAccessibilityIncrementAction]) [self accessibilityPerformIncrement];
    else if ([action isEqualToString:NSAccessibilityDecrementAction]) [self accessibilityPerformDecrement];
    else [super accessibilityPerformAction:action];
}
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    if (selector == @selector(setAccessibilityValue:)) {
        CJGuiInternalComposableSceneNode *node = [self currentNode];
        return node && node.node.scrollRangePresent != 0 &&
            [self.area.overlay accessibilityNodeIsInCurrentScope:node];
    }
    if (selector == @selector(accessibilityPerformIncrement) ||
        selector == @selector(accessibilityPerformDecrement)) return [self currentNode] != nil;
    return [super isAccessibilitySelectorAllowed:selector];
}
- (id)accessibilityMinValue { return [self currentNode] ? @0.0 : nil; }
- (id)accessibilityMaxValue { return [self currentNode] ? @1.0 : nil; }
- (id)accessibilityParent { return self.area; }
- (NSAccessibilityOrientation)accessibilityOrientation { return NSAccessibilityOrientationVertical; }
@end


@interface CJGuiInternalComposableAccessibilityRowAction : CJGuiInternalComposableAccessibilityAction
@end
@implementation CJGuiInternalComposableAccessibilityRowAction
- (BOOL)isAccessibilityDisclosed {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.node.semanticRole == 5 && (node.node.semanticState & 4u) != 0;
}
- (BOOL)isAccessibilityExpanded { return [self isAccessibilityDisclosed]; }
- (NSInteger)accessibilityDisclosureLevel {
    CJGuiInternalComposableSceneNode *node = [self currentNode];
    return node && node.node.semanticRole == 5 ? (NSInteger)node.node.semanticLevel : 0;
}
@end
