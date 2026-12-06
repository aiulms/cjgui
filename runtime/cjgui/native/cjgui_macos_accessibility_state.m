#import "cjgui_macos_accessibility_state.h"
#include <math.h>

static BOOL CjguiAccessibilityIsTextInput(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

static NSString *const CjguiAXExpandedChanged = @"AXExpandedChanged";
static NSString *const CjguiAXMenuOpened = @"AXMenuOpened";

static NSTimeInterval CjguiAXDirectPopupSpeechInterval(void) {
    const char *value = getenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS");
    if (!value || !*value) return 1.0;
    unsigned milliseconds = 0;
    for (; *value; value++) {
        if (*value < '0' || *value > '9') return 1.0;
        milliseconds = MIN(milliseconds * 10 + (unsigned)(*value - '0'), 3000u);
    }
    return milliseconds / 1000.0;
}

enum {
    CjguiAXExpandable = 2u,
    CjguiAXExpanded = 4u
};

static BOOL CjguiAccessibilityIsPopupOpener(uint32_t role) {
    return role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON || role == CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON;
}

static BOOL CjguiAccessibilityIsPopupContainer(uint32_t role) {
    return role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU || role == CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG;
}

BOOL CjguiAccessibilityIsPopupControl(uint32_t role) {
    return CjguiAccessibilityIsPopupOpener(role) || role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM;
}

BOOL CjguiComposableNodeIsAccessibilityElement(id<CjguiMacAccessibilityNode> node) {
    if (!node) return NO;
    // Disabled controls remain discoverable so an assistive client can tell
    // why the visible action cannot run. Static text is likewise a first
    // class semantic object even though it never receives pointer input.
    uint32_t kind = node.node.nodeKind;
    return node.node.isInteractive != 0 || kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        CjguiAccessibilityIsTextInput(kind) || kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TABS ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
        node.node.semanticRole == 4 || node.node.semanticRole == 5 ||
        CjguiAccessibilityIsPopupControl(node.node.semanticRole) ||
        CjguiAccessibilityIsPopupContainer(node.node.semanticRole);
}

BOOL CjguiAccessibilitySameText(NSString *left, NSString *right) {
    return left == right || (left != nil && right != nil && [left isEqualToString:right]);
}

@interface CJGuiInternalComposableAccessibilityAction ()
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *overlay;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *node;
@property(nonatomic, copy) NSString *identityKey;
@property(nonatomic, weak) id semanticParent;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *semanticChildren;
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay node:(CJGuiInternalComposableSceneNode *)node;
- (id<CjguiMacAccessibilityNode>)currentNode;
- (NSView<CjguiMacAccessibilityHost> *)accessibilityHost;
@end

// In this machine's VoiceOver probes, NSScrollView received page scrolling
// through its clip view while the attempted custom AX elements did not.
// Use that narrow AppKit adapter here; this is not a universal restriction on
// custom NSAccessibilityElement controls. Accepted viewport facts remain the
// authority, and native changes only enqueue the existing bounded wheel intent.
@class CJGuiInternalComposableAccessibilityProxyScroller;
@interface CJGuiInternalComposableAccessibilityScrollAreaView ()
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *overlay;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *node;
@property(nonatomic, copy) NSString *identityKey;
@property(nonatomic, weak) id semanticParent;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *semanticChildren;
@property(nonatomic, strong) NSView *acceptedDocumentView;
#ifndef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) BOOL syncingAcceptedScroll;
#endif
@property(nonatomic, assign) BOOL scrollGestureActive;
@property(nonatomic, assign) uint64_t scrollGestureGeneration;
@property(nonatomic, assign) CGFloat lastProxyOffset;
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay
                           node:(CJGuiInternalComposableSceneNode *)node;
- (id<CjguiMacAccessibilityNode>)currentNode;
- (NSView<CjguiMacAccessibilityHost> *)accessibilityHost;
- (void)cancelScrollGesture;
- (void)syncAcceptedScrollFacts;
- (void)notifyScrollValueChanged;
@end

// The standard NSScroller of the proxy. Its AX value is the accepted fraction
// (never a second native offset) and writes enter the accepted wheel FIFO.
@interface CJGuiInternalComposableAccessibilityProxyScroller : NSScroller
@property(nonatomic, weak) CJGuiInternalComposableAccessibilityScrollAreaView *area;
@end

// Native accessibility wrappers for accepted controls and scroll areas.

@implementation CJGuiInternalComposableAccessibilityAction

- (NSView<CjguiMacAccessibilityHost> *)accessibilityHost {
    return (NSView<CjguiMacAccessibilityHost> *)self.overlay;
}
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay node:(CJGuiInternalComposableSceneNode *)node {
    self = [super init];
    if (!self) return nil;
    self.overlay = overlay;
    self.node = node;
    self.semanticChildren = [NSMutableArray array];
    return self;
}
- (id<CjguiMacAccessibilityNode>)currentNode {
    // Once published, a retired wrapper may never acquire a later node that
    // happens to reuse its numeric id or projection version.
    if (self.identityKey.length > 0 && ![self.accessibilityHost accessibilityProviderIsCurrent:self identityKey:self.identityKey]) return nil;
    return [self.accessibilityHost accessibilityLiveNodeForNode:(id<CjguiMacAccessibilityNode>)self.node];
}
- (id)accessibilityParent { return [self currentNode] ? (self.semanticParent ?: self.accessibilityHost) : nil; }
- (NSArray<id> *)accessibilityChildren { return [self currentNode] ? [self.semanticChildren copy] : @[]; }
- (id)accessibilityWindow { return [self currentNode] ? self.accessibilityHost.window : nil; }
- (id)accessibilityTopLevelUIElement { return [self currentNode] ? self.accessibilityHost.window : nil; }
- (BOOL)isAccessibilityElement { return [self currentNode] != nil; }
- (NSAccessibilityRole)accessibilityRole {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    uint32_t kind = node ? node.node.nodeKind : 0;
    uint32_t semanticRole = node ? node.node.semanticRole : 0;
    if (semanticRole == 1) return NSAccessibilityTabGroupRole;
    if (semanticRole == 2) return NSAccessibilityRadioButtonRole;
    if (semanticRole == 3) return NSAccessibilityScrollAreaRole;
    if (semanticRole == 4) return NSAccessibilityOutlineRole;
    if (semanticRole == 5) return NSAccessibilityRowRole;
    if (semanticRole == 6) return NSAccessibilityButtonRole;
    if (semanticRole == 7) return NSAccessibilityCheckBoxRole;
    switch (semanticRole) {
        case CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON: return NSAccessibilityMenuButtonRole;
        case CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON: return NSAccessibilityPopUpButtonRole;
        case CJGUI_COMPOSABLE_UI_SEMANTIC_MENU: return NSAccessibilityMenuRole;
        case CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM: return NSAccessibilityMenuItemRole;
        case CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG: return NSAccessibilityGroupRole;
    }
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
    if (CjguiAccessibilityIsTextInput(kind)) return NSAccessibilityTextFieldRole;
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node ? (node.semanticLabel.length > 0 ? node.semanticLabel :
        (node.label.length > 0 ? node.label : node.value)) : @"";
}
- (NSString *)accessibilityHelp {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node.semanticHelp.length > 0 ? node.semanticHelp : nil;
}
- (NSString *)accessibilityTitle {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (node && node.semanticLabel.length > 0 &&
        (CjguiAccessibilityIsPopupControl(node.node.semanticRole) ||
         CjguiAccessibilityIsPopupContainer(node.node.semanticRole))) return node.semanticLabel;
    return node && node.label.length > 0 ? node.label : nil;
}
- (NSString *)accessibilityIdentifier {
    // The accepted public semantic identity is the exact address of this
    // instance. A driver or assistant targets one node by its stable id instead
    // of guessing from the rendered caption, which two rows may share.
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node.semanticId.length > 0 ? node.semanticId : nil;
}
- (id)accessibilityValue {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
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
    return CjguiAccessibilityIsTextInput(node.node.nodeKind) ? [self.accessibilityHost accessibilityCurrentTextForNode:node] : node.value;
}
- (id)accessibilityMinValue {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER
        ? @(node.node.pointerControlMinimum) : nil;
}
- (id)accessibilityMaxValue {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER
        ? @(node.node.pointerControlMaximum) : nil;
}
- (BOOL)isAccessibilitySelected {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NO;
    if (node.node.semanticRole == 5 || node.node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM)
        return (node.node.semanticState & 1u) != 0;
    return node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE && node.node.tabSelected != 0;
}
// AppKit derives advertised actions and writability from protocol selectors,
// even when the legacy action/attribute methods below return narrower lists.
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NO;
    uint32_t kind = node.node.nodeKind;
    BOOL actionable = [self.accessibilityHost accessibilityNodeIsActionable:node];
    if (selector == @selector(setAccessibilityValue:))
        return actionable && (CjguiAccessibilityIsTextInput(kind) ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT);
    if (selector == @selector(accessibilityPerformIncrement) || selector == @selector(accessibilityPerformDecrement))
        return actionable && kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER;
    if (selector == @selector(accessibilityPerformPress))
        return actionable && (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
            kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC);
    if (selector == @selector(setAccessibilityFocused:))
        return node.node.isInteractive && [self.accessibilityHost accessibilityNodeIsInCurrentScope:node] &&
            (CjguiAccessibilityIsTextInput(kind) || kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA || actionable);
    if (selector == @selector(setAccessibilitySelectedTextRange:))
        return CjguiAccessibilityIsTextInput(kind) && node.node.isInteractive &&
            [self.accessibilityHost accessibilityNodeIsInCurrentScope:node];
    return [super isAccessibilitySelectorAllowed:selector];
}

- (BOOL)accessibilityIsAttributeSettable:(NSAccessibilityAttributeName)attribute {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NO;
    uint32_t kind = node.node.nodeKind;
    if ([attribute isEqualToString:NSAccessibilitySelectedTextRangeAttribute]) {
        return CjguiAccessibilityIsTextInput(kind) && node.node.isInteractive != 0 &&
            [self.accessibilityHost accessibilityNodeIsInCurrentScope:node];
    }
    if (![attribute isEqualToString:NSAccessibilityValueAttribute]) return NO;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) return [self.accessibilityHost accessibilityNodeIsActionable:node];
    return CjguiAccessibilityIsTextInput(kind) && [self.accessibilityHost accessibilityNodeIsActionable:node];
}

- (BOOL)accessibilityIsEnabled {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NO;
    // The accepted disabled fact (semanticState bit 8) wins over pointer
    // capability for EVERY kind. A generated action/field keeps isInteractive
    // even when the owner marks it unavailable, so deriving enabled from
    // isInteractive alone advertised a visually disabled control as operable.
    if ((node.node.semanticState & 8u) != 0) return NO;
    if (node.node.semanticRole == 5 || CjguiAccessibilityIsPopupContainer(node.node.semanticRole)) return YES;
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
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && CjguiAccessibilityIsTextInput(node.node.nodeKind) && [self.accessibilityHost accessibilityNodeIsActionable:node];
}
- (NSArray<NSAccessibilityActionName> *)accessibilityActionNames {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return @[];
    if (![self.accessibilityHost accessibilityNodeIsActionable:node]) return @[];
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
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node ? NSAccessibilityFrameInView(self.accessibilityHost,
        NSIntersectionRect([self.accessibilityHost accessibilityLocalRectForNode:node], [self.accessibilityHost accessibilityLocalClipForNode:node])) : NSZeroRect;
}
- (NSPoint)accessibilityPosition { return [self accessibilityFrame].origin; }
- (NSSize)accessibilitySize { return [self accessibilityFrame].size; }
- (NSRect)accessibilityFrameInParentSpace {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NSZeroRect;
    NSRect rect = NSIntersectionRect([self.accessibilityHost accessibilityLocalRectForNode:node], [self.accessibilityHost accessibilityLocalClipForNode:node]);
    id<CjguiMacAccessibilityNode> parent = [self.semanticParent currentNode];
    if (parent) {
        NSRect parentRect = [self.accessibilityHost accessibilityLocalRectForNode:parent];
        rect.origin.x -= parentRect.origin.x;
        rect.origin.y -= parentRect.origin.y;
    }
    return rect;
}
- (BOOL)accessibilityFocused { return [self.accessibilityHost accessibilityNodeIsFocused:[self currentNode]]; }
- (BOOL)isAccessibilityFocused { return [self accessibilityFocused]; }
- (void)setAccessibilityFocused:(BOOL)focused { [self accessibilitySetFocused:focused]; }
- (void)accessibilitySetFocused:(BOOL)focused {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!focused || !node || ![self.accessibilityHost accessibilityNodeIsInCurrentScope:node]) return;
    if ((CjguiAccessibilityIsTextInput(node.node.nodeKind) ||
         node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA) && node.node.isInteractive != 0) {
        [self.accessibilityHost accessibilityFocusNode:node];
    } else if ([self.accessibilityHost accessibilityNodeIsActionable:node]) {
        [self.accessibilityHost accessibilityFocusNode:node];
    }
}
- (NSRange)accessibilitySelectedTextRange {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node || !CjguiAccessibilityIsTextInput(node.node.nodeKind) || ![self.accessibilityHost accessibilityNodeIsFocused:node]) {
        return NSMakeRange(NSNotFound, 0);
    }
    return [self.accessibilityHost accessibilityNativeSelectedRange];
}
- (void)accessibilitySetSelectedTextRange:(NSValue *)value {
    if (![value respondsToSelector:@selector(rangeValue)]) return;
    [self.accessibilityHost accessibilitySetSelectedTextRange:value.rangeValue forNode:[self currentNode]];
}
- (void)setAccessibilitySelectedTextRange:(NSRange)range {
    [self.accessibilityHost accessibilitySetSelectedTextRange:range forNode:[self currentNode]];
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
- (BOOL)accessibilityPerformPress { return [self.accessibilityHost accessibilityPerformPressForNode:[self currentNode]]; }
- (BOOL)accessibilityPerformIncrement {
    return [self.accessibilityHost accessibilityAdjustSliderForNode:[self currentNode] increment:YES];
}
- (BOOL)accessibilityPerformDecrement {
    return [self.accessibilityHost accessibilityAdjustSliderForNode:[self currentNode] increment:NO];
}
- (void)accessibilityPerformAction:(NSAccessibilityActionName)action {
    if ([action isEqualToString:NSAccessibilityPressAction]) [self accessibilityPerformPress];
    else if ([action isEqualToString:NSAccessibilityIncrementAction]) [self accessibilityPerformIncrement];
    else if ([action isEqualToString:NSAccessibilityDecrementAction]) [self accessibilityPerformDecrement];
}
- (void)accessibilitySetValue:(id)value {
    [self.accessibilityHost accessibilitySetValue:value forNode:[self currentNode]];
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

- (NSView<CjguiMacAccessibilityHost> *)accessibilityHost {
    return (NSView<CjguiMacAccessibilityHost> *)self.overlay;
}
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
- (id<CjguiMacAccessibilityNode>)currentNode {
    if (self.identityKey.length > 0 && ![self.accessibilityHost accessibilityProviderIsCurrent:self identityKey:self.identityKey]) return nil;
    return [self.accessibilityHost accessibilityLiveNodeForNode:(id<CjguiMacAccessibilityNode>)self.node];
}
// Mouse input belongs to the self-drawn canvas underneath; the proxy exists
// only as the platform scroll surface.
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (NSAccessibilityRole)accessibilityRole {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NSAccessibilityGroupRole;
    return node.node.semanticRole == 4 ? NSAccessibilityOutlineRole : NSAccessibilityScrollAreaRole;
}
- (NSString *)accessibilityLabel {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node ? (node.semanticLabel.length > 0 ? node.semanticLabel :
        (node.label.length > 0 ? node.label : node.value)) : @"";
}
- (NSString *)accessibilityIdentifier {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node.semanticId.length > 0 ? node.semanticId : nil;
}
- (id)accessibilityParent { return [self currentNode] ? (self.semanticParent ?: self.accessibilityHost) : nil; }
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
- (BOOL)accessibilityFocused { return [self.accessibilityHost accessibilityNodeIsFocused:[self currentNode]]; }
- (BOOL)isAccessibilityFocused { return [self accessibilityFocused]; }
- (void)setAccessibilityFocused:(BOOL)focused { [self accessibilitySetFocused:focused]; }
- (void)accessibilitySetFocused:(BOOL)focused {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!focused || !node || node.node.isInteractive == 0 ||
        ![self.accessibilityHost accessibilityNodeIsInCurrentScope:node]) return;
    [self.accessibilityHost accessibilityFocusNode:node];
}
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    if (selector == @selector(setAccessibilityFocused:)) {
        id<CjguiMacAccessibilityNode> node = [self currentNode];
        return node && node.node.isInteractive != 0 &&
            [self.accessibilityHost accessibilityNodeIsInCurrentScope:node];
    }
    return [super isAccessibilitySelectorAllowed:selector];
}
- (NSRect)accessibilityFrame {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node ? NSAccessibilityFrameInView(self.accessibilityHost,
        NSIntersectionRect([self.accessibilityHost accessibilityLocalRectForNode:node], [self.accessibilityHost accessibilityLocalClipForNode:node])) : NSZeroRect;
}
- (NSRect)accessibilityFrameInParentSpace {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node) return NSZeroRect;
    NSRect rect = NSIntersectionRect([self accessibilityFrame],
        NSAccessibilityFrameInView(self.accessibilityHost, [self.accessibilityHost accessibilityLocalRectForNode:node]));
    id parent = self.semanticParent;
    if (!parent || ![parent respondsToSelector:@selector(currentNode)]) return rect;
    id<CjguiMacAccessibilityNode> parentNode = [parent currentNode];
    if (!parentNode) return rect;
    NSRect parentRect = [self.accessibilityHost accessibilityLocalRectForNode:parentNode];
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
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    // Losing scope/range/identity cancels immediately, even during a native
    // animation. Only a continuing admitted binding may defer synchronization.
    if (!node || ![self.accessibilityHost accessibilityScrollNodeIsAdmitted:node]) [self cancelScrollGesture];
    if (!node) return;
    // A native scroll animation (VoiceOver page scroll, scroller drag) owns the
    // clip position until it settles. Re-projecting the accepted offset during
    // the animation would cancel it mid-flight, so the projection resumes once
    // the gesture has been quiet for one settle interval.
    if (self.scrollGestureActive) return;
    self.syncingAcceptedScroll = YES;
    NSRect frame = [self.accessibilityHost accessibilityLocalRectForNode:node];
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
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node || ![self.accessibilityHost accessibilityScrollNodeIsAdmitted:node]) {
        [self syncAcceptedScrollFacts];
        return;
    }
    CGFloat offset = self.contentView.bounds.origin.y;
    CGFloat delta = offset - self.lastProxyOffset;
    if (!isfinite(offset) || !isfinite(delta) ||
        (delta != 0 && ![self.accessibilityHost accessibilityEnqueueScrollDelta:-delta forNode:node])) {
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
- (id<CjguiMacAccessibilityNode>)currentNode { return [self.area currentNode]; }
- (id)accessibilityValue {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    if (!node || node.node.scrollProjectionPresent == 0 || node.node.scrollRangePresent == 0) return nil;
    int64_t span = node.node.scrollMaximum - node.node.scrollMinimum;
    if (span <= 0) return nil;
    double fraction = (double)(node.node.scrollOffset - node.node.scrollMinimum) / (double)span;
    return @(MAX(0.0, MIN(1.0, fraction)));
}
- (void)accessibilitySetValue:(id)value {
    [self.area.accessibilityHost accessibilitySetScrollBarFraction:value forNode:[self currentNode]];
}
- (void)setAccessibilityValue:(id)value { [self accessibilitySetValue:value]; }
- (NSArray<NSAccessibilityActionName> *)accessibilityActionNames {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && node.node.scrollRangePresent != 0
        ? @[ NSAccessibilityIncrementAction, NSAccessibilityDecrementAction ] : @[];
}
- (BOOL)accessibilityPerformIncrement {
    return [self.area.accessibilityHost accessibilityScrollNodeByPage:[self currentNode] direction:1];
}
- (BOOL)accessibilityPerformDecrement {
    return [self.area.accessibilityHost accessibilityScrollNodeByPage:[self currentNode] direction:-1];
}
- (void)accessibilityPerformAction:(NSAccessibilityActionName)action {
    if ([action isEqualToString:NSAccessibilityIncrementAction]) [self accessibilityPerformIncrement];
    else if ([action isEqualToString:NSAccessibilityDecrementAction]) [self accessibilityPerformDecrement];
    else [super accessibilityPerformAction:action];
}
- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector {
    if (selector == @selector(setAccessibilityValue:)) {
        id<CjguiMacAccessibilityNode> node = [self currentNode];
        return node && node.node.scrollRangePresent != 0 &&
            [self.area.accessibilityHost accessibilityNodeIsInCurrentScope:node];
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
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && node.node.semanticRole == 5 && (node.node.semanticState & 4u) != 0;
}
- (BOOL)isAccessibilityExpanded { return [self isAccessibilityDisclosed]; }
- (NSInteger)accessibilityDisclosureLevel {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && node.node.semanticRole == 5 ? (NSInteger)node.node.semanticLevel : 0;
}
@end

// One accepted AppKit graph per overlay. A provider can outlive its scene
// through an accessibility client, so retire its identity before reusing it.
@interface CjguiMacAXPopupOpener : CJGuiInternalComposableAccessibilityAction
@end

@implementation CjguiMacAXPopupOpener
- (BOOL)isAccessibilityExpanded {
    id<CjguiMacAccessibilityNode> node = [self currentNode];
    return node && (node.node.semanticState & CjguiAXExpanded) != 0;
}
@end

@interface CjguiMacAXDialog : CJGuiInternalComposableAccessibilityAction
@end

@implementation CjguiMacAXDialog
- (NSAccessibilitySubrole)accessibilitySubrole {
    return [self currentNode] ? NSAccessibilityDialogSubrole : nil;
}
- (NSString *)accessibilityRoleDescription {
    return [self currentNode] ? NSAccessibilityRoleDescription(NSAccessibilityGroupRole, NSAccessibilityDialogSubrole) : nil;
}
@end

// Capture accepted facts before providers are reconciled again. Provider
// identity distinguishes a reopened popup from a retired incarnation.
@interface CjguiMacAXPopupFact : NSObject
@property(nonatomic, strong) CJGuiInternalComposableAccessibilityAction *action;
@property(nonatomic, strong) CJGuiInternalComposableAccessibilityAction *parent;
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *label;
@property(nonatomic) uint32_t role;
- (BOOL)matchesFact:(CjguiMacAXPopupFact *)fact;
@end

@implementation CjguiMacAXPopupFact
- (BOOL)matchesFact:(CjguiMacAXPopupFact *)fact {
    return fact && self.action == fact.action && self.parent == fact.parent && self.role == fact.role &&
        CjguiAccessibilitySameText(self.key, fact.key) && CjguiAccessibilitySameText(self.label, fact.label);
}
@end

@implementation CjguiMacAccessibilityProjection {
    __weak NSView<CjguiMacAccessibilityHost> *_host;
    __weak id _lastNotifiedFocusElement;
    NSArray<CjguiMacAXPopupFact *> *_acceptedPopups;
    NSArray<CjguiMacAXPopupFact *> *_notifiedPopups;
    NSMutableOrderedSet<CJGuiInternalComposableAccessibilityAction *> *_popupValueChanges;
    BOOL _popupNotificationPending;
    BOOL _insidePopupActivationFocus;
    __weak CJGuiInternalComposableAccessibilityAction *_directPopupOpener;
    NSTimeInterval _directPopupOpenerFocusTime;
    NSTimeInterval _directPopupDeadline;
    CjguiMacAXPopupFact *_delayedPopup;
    uint64_t _popupDeliveryGeneration;
    __weak CJGuiInternalComposableAccessibilityAction *_popupAwaitingFocus;
    NSDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *_actionsByIdentity;
}
- (instancetype)initWithHost:(NSView<CjguiMacAccessibilityHost> *)host {
    self = [super init];
    if (self) {
        _host = host;
        _actions = @[];
        _actionsByIdentity = @{};
        _roots = @[];
    }
    return self;
}

- (NSView<CjguiMacAccessibilityHost> *)host { return _host; }

- (BOOL)containsProvider:(id)provider identityKey:(NSString *)identityKey {
    return _actionsByIdentity[identityKey] == provider;
}

- (id)focusedElement {
    for (CJGuiInternalComposableAccessibilityAction *action in _actions) {
        if (action.accessibilityFocused) return action;
    }
    return self.host;
}

- (void)postNotification:(NSAccessibilityNotificationName)name target:(id)target userInfo:(NSDictionary *)userInfo {
    if (!target) return;
    if (userInfo) NSAccessibilityPostNotificationWithUserInfo(target, name, userInfo);
    else NSAccessibilityPostNotification(target, name);
#ifdef CJGUI_INTERNAL_TESTING
    [self.host recordAccessibilityNotification];
    if (self.notificationObserver) self.notificationObserver(target, name, userInfo);
#endif
}

- (void)postValueChangedForAction:(CJGuiInternalComposableAccessibilityAction *)action {
    [self postNotification:NSAccessibilityValueChangedNotification target:action userInfo:nil];
    if ([action isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) {
        [(CJGuiInternalComposableAccessibilityScrollAreaView *)action notifyScrollValueChanged];
    }
}

- (BOOL)isCurrentAction:(CJGuiInternalComposableAccessibilityAction *)action {
    return action && [self containsProvider:action identityKey:action.identityKey];
}

- (void)publishFocus:(id)target {
    if (!target || _lastNotifiedFocusElement == target) return;
    _lastNotifiedFocusElement = target;
    _directPopupOpenerFocusTime = NSProcessInfo.processInfo.systemUptime;
    [self postNotification:NSAccessibilityFocusedUIElementChangedNotification target:target userInfo:nil];
}

- (BOOL)popupFocusMatches:(CJGuiInternalComposableAccessibilityAction *)action {
    if (!_popupAwaitingFocus) return YES;
    for (id ancestor = action; ancestor; ancestor = [ancestor semanticParent]) {
        if (ancestor == _popupAwaitingFocus) {
            _popupAwaitingFocus = nil;
            return YES;
        }
    }
    // Popup children normally descend from the named container. When a
    // separately painted input has no graph parent, its accepted input scope
    // is also sufficient. A base control or overlay fallback is not.
    id<CjguiMacAccessibilityNode> popup = (id)_popupAwaitingFocus.node;
    id<CjguiMacAccessibilityNode> candidate = (id)action.node;
    if (candidate && popup && popup.node.inputScope != 0 &&
        candidate.node.inputScope == popup.node.inputScope) {
        _popupAwaitingFocus = nil;
        return YES;
    }
    return NO;
}

- (void)publishPopupTransition {
    // Read the newest accepted tree at delivery. Native focus and its
    // NSTextInputClient already changed in-line, including for typed input.
    _popupNotificationPending = NO;
    _delayedPopup = nil;
    NSArray<CjguiMacAXPopupFact *> *previous = _notifiedPopups;
    NSArray<CjguiMacAXPopupFact *> *current = _acceptedPopups;
    _notifiedPopups = current;
    if (!self.host) return;
    NSArray *valueChanges = _popupValueChanges.array;
    [_popupValueChanges removeAllObjects];

    NSMutableDictionary<NSString *, CjguiMacAXPopupFact *> *previousByIdentity = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, CjguiMacAXPopupFact *> *currentByIdentity = [NSMutableDictionary dictionary];
    for (CjguiMacAXPopupFact *fact in previous) previousByIdentity[fact.action.identityKey] = fact;
    for (CjguiMacAXPopupFact *fact in current) currentByIdentity[fact.action.identityKey] = fact;

    NSMutableOrderedSet *changedElements = [NSMutableOrderedSet orderedSet];
    for (CjguiMacAXPopupFact *fact in previous.reverseObjectEnumerator) {
        CjguiMacAXPopupFact *replacement = currentByIdentity[fact.action.identityKey];
        if ([fact matchesFact:replacement]) continue;
        if (CjguiAccessibilityIsPopupContainer(fact.role)) {
            if (!replacement || replacement.parent != fact.parent || replacement.action != fact.action) {
                // The old popup may already be detached from the accepted AX tree.
                id attachment = [self isCurrentAction:fact.parent] ? fact.parent : self.host;
                if (fact.role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
                    [self postNotification:NSAccessibilityLayoutChangedNotification target:attachment userInfo:nil];
                else
                    [changedElements addObject:attachment];
            }
        } else if ([self isCurrentAction:fact.action] && replacement.action != fact.action) {
            [self postNotification:CjguiAXExpandedChanged target:fact.action userInfo:nil];
        }
    }

    CjguiMacAXPopupFact *awaiting = _popupAwaitingFocus ? currentByIdentity[_popupAwaitingFocus.identityKey] : nil;
    if (!awaiting || awaiting.action != _popupAwaitingFocus || !CjguiAccessibilityIsPopupContainer(awaiting.role))
        _popupAwaitingFocus = nil;
    NSString *announcement = nil;
    for (CjguiMacAXPopupFact *fact in current) {
        if ([fact matchesFact:previousByIdentity[fact.action.identityKey]]) continue;
        if (CjguiAccessibilityIsPopupContainer(fact.role)) {
            if (![self isCurrentAction:fact.action]) continue;
            if (fact.role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
                [self postNotification:CjguiAXMenuOpened target:fact.action userInfo:nil];
            else
                [changedElements addObject:fact.action];
            _popupAwaitingFocus = fact.action;
            announcement = fact.label;
        } else {
            [self postNotification:CjguiAXExpandedChanged target:fact.action userInfo:nil];
        }
    }
    if (changedElements.count > 0) {
        [self postNotification:NSAccessibilityLayoutChangedNotification target:self.host
                      userInfo:@{ NSAccessibilityUIElementsKey: changedElements.array }];
    }
    for (CJGuiInternalComposableAccessibilityAction *action in valueChanges) {
        if ([self isCurrentAction:action]) [self postValueChangedForAction:action];
    }
    id focused = [self focusedElement];
    if (focused != self.host && [self popupFocusMatches:focused]) [self publishFocus:focused];

    // The label comes from the consumer's already localized semantic text.
    // Enable only if native structural context needs a VoiceOver fallback.
    const char *fallback = getenv("CJGUI_AX_POPUP_ANNOUNCEMENT");
    if (announcement.length > 0 && fallback && strcmp(fallback, "1") == 0) {
        [self postNotification:NSAccessibilityAnnouncementRequestedNotification target:NSApp ?: (id)self.host
                      userInfo:@{ NSAccessibilityAnnouncementKey: announcement,
                                  NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium) }];
    }
}

- (void)noteDirectPopupActivationForNode:(id<CjguiMacAccessibilityNode>)node {
    // Only the exact opener whose focus was posted can owe speech time.
    _directPopupOpener = nil;
    CJGuiInternalComposableAccessibilityAction *opener =
        node.semanticRowKey.length ? [self actionForNode:node] : nil;
    if (!opener || opener != _lastNotifiedFocusElement) return;
    NSTimeInterval deadline = _directPopupOpenerFocusTime + CjguiAXDirectPopupSpeechInterval();
    if (deadline <= NSProcessInfo.processInfo.systemUptime) return;
    _directPopupOpener = opener;
    _directPopupDeadline = deadline;
}

- (BOOL)queuePopupTransition:(NSArray<CjguiMacAXPopupFact *> *)facts {
    BOOL changed = facts.count != _acceptedPopups.count;
    for (NSUInteger i = 0; !changed && i < facts.count; i++) changed = ![facts[i] matchesFact:_acceptedPopups[i]];
    if (!changed) return _popupNotificationPending;

    CjguiMacAXPopupFact *directDestination = nil;
    BOOL delayedStillCurrent = NO;
    for (CjguiMacAXPopupFact *fact in facts) {
        if (_delayedPopup && [fact matchesFact:_delayedPopup]) delayedStillCurrent = YES;
        if (!_directPopupOpener || fact.parent != _directPopupOpener ||
            !CjguiAccessibilityIsPopupContainer(fact.role)) continue;
        BOOL alreadyAccepted = NO;
        for (CjguiMacAXPopupFact *old in _acceptedPopups) {
            if ([fact matchesFact:old]) { alreadyAccepted = YES; break; }
        }
        if (!alreadyAccepted) directDestination = fact;
    }
    _acceptedPopups = facts;

    // Protect the remainder of the opener's focus speech interval. It
    // starts at the posted focus notification. A close or
    // replacement invalidates the pending delivery, so its timer cannot
    // announce a retired popup or intercept keyboard/IME input.
    NSTimeInterval delay = directDestination ? _directPopupDeadline - NSProcessInfo.processInfo.systemUptime : 0;
    if (directDestination) _directPopupOpener = nil;
    if (delay <= 0 && _popupNotificationPending && (!_delayedPopup || delayedStillCurrent)) return YES;

    _delayedPopup = delay > 0 ? directDestination : nil;
    _popupNotificationPending = YES;
    uint64_t generation = ++_popupDeliveryGeneration;
    __weak CjguiMacAccessibilityProjection *projection = self;
    void (^deliver)(void) = ^{
        CjguiMacAccessibilityProjection *live = projection;
        if (live && live->_popupDeliveryGeneration == generation) [live publishPopupTransition];
    };
    if (delay > 0)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), deliver);
    else
        dispatch_async(dispatch_get_main_queue(), deliver);
    return YES;
}

- (void)reconcile {
    NSAssert(NSThread.isMainThread, @"Accepted AX trees belong to the main thread");
    NSView<CjguiMacAccessibilityHost> *host = self.host;
    NSArray<id<CjguiMacAccessibilityNode>> *nodes = host.accessibilityAcceptedNodes;
    // One accepted projection owns one bounded AX graph. The map is per
    // window/overlay, so a wrapper cannot cross windows. Its binding key
    // includes the Cangjie operation target; a rebind retires the old object
    // even if nodeId/resourceId/kind happen to remain equal.
    NSMutableDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *nextByKey =
        [NSMutableDictionary dictionary];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *next = [NSMutableArray array];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *roots = [NSMutableArray array];
    NSMutableArray *previousParents = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *actionsBySemanticKey = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *ends = [NSMutableArray array];
    NSMutableArray<id> *ancestors = [NSMutableArray array];
    NSMutableDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *rows = [NSMutableDictionary dictionary];
    NSMutableArray<CJGuiInternalComposableAccessibilityAction *> *valueChanges = [NSMutableArray array];
    BOOL structureChanged = _actions.count == 0 && nodes.count > 0;
    NSUInteger index = 0;
    for (id<CjguiMacAccessibilityNode> node in nodes) {
        while (ends.count > 0 && index >= ends.lastObject.unsignedIntegerValue) {
            [ends removeLastObject]; [ancestors removeLastObject];
        }
        CJGuiInternalComposableAccessibilityAction *parent = nil;
        if (ancestors.count > 0 && ancestors.lastObject != [NSNull null]) parent = ancestors.lastObject;
        BOOL visible = node.node.width > 0 && node.node.height > 0 &&
            node.node.clipWidth > 0 && node.node.clipHeight > 0;
        if (visible && CjguiComposableNodeIsAccessibilityElement(node)) {
            NSString *binding = node.semanticBindingKey.length > 0 ? node.semanticBindingKey : (node.semanticId ?: @"");
            NSString *key = [NSString stringWithFormat:@"%llu/%lld/%u/%lld/%lu:%@",
                (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
                node.node.nodeKind, (long long)node.node.semanticIncarnation,
                (unsigned long)binding.length, binding];
            // Duplicate identities in one malformed projection must not alias
            // one mutable AX object. The second remains a separate ephemeral
            // element and cannot retarget an earlier reference.
            if (nextByKey[key]) key = [key stringByAppendingFormat:@"#%lu", (unsigned long)index];
            CJGuiInternalComposableAccessibilityAction *action = _actionsByIdentity[key];
            Class actionClass = [CJGuiInternalComposableAccessibilityAction class];
            if (node.node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG) {
                actionClass = CjguiMacAXDialog.class;
            } else if (CjguiAccessibilityIsPopupOpener(node.node.semanticRole) &&
                       (node.node.semanticState & CjguiAXExpandable)) {
                actionClass = CjguiMacAXPopupOpener.class;
            } else if (node.node.semanticRole == 5) {
                actionClass = [CJGuiInternalComposableAccessibilityRowAction class];
            } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
                       node.node.semanticRole == 3) {
                actionClass = [CJGuiInternalComposableAccessibilityScrollAreaView class];
            } else if (CjguiAccessibilityIsTextInput(node.node.nodeKind)) {
                actionClass = [CJGuiInternalComposableAccessibilityTextAction class];
            }
            // The cache key excludes semanticRole: a stable node identity may
            // change role, and the optional AX getters are class capabilities.
            if (action && ![action isMemberOfClass:actionClass]) {
                structureChanged = YES;
                action = nil;
            }
            if (!action) {
                action = [[actionClass alloc] initWithOverlay:(CJGuiInternalComposableSceneOverlay *)host
                                               node:(CJGuiInternalComposableSceneNode *)node];
                structureChanged = YES;
            } else {
                id<CjguiMacAccessibilityNode> priorNode = (id<CjguiMacAccessibilityNode>)action.node;
                CjguiInternalRendererComposableNode prior = priorNode.node;
                CjguiInternalRendererComposableNode current = node.node;
                if (prior.x != current.x || prior.y != current.y || prior.width != current.width ||
                    prior.height != current.height || prior.clipX != current.clipX || prior.clipY != current.clipY ||
                    prior.clipWidth != current.clipWidth || prior.clipHeight != current.clipHeight ||
                    prior.semanticRole != current.semanticRole ||
                    !CjguiAccessibilitySameText(priorNode.semanticRowKey, node.semanticRowKey) ||
                    !CjguiAccessibilitySameText(priorNode.semanticParentRowKey, node.semanticParentRowKey)) {
                    structureChanged = YES;
                }
                uint32_t valueStateMask = CjguiAccessibilityIsPopupOpener(current.semanticRole)
                    ? ~(uint32_t)CjguiAXExpanded : UINT32_MAX;
                if (!CjguiAccessibilitySameText(priorNode.value, node.value) ||
                    !CjguiAccessibilitySameText(priorNode.label, node.label) ||
                    !CjguiAccessibilitySameText(priorNode.semanticLabel, node.semanticLabel) ||
                    !CjguiAccessibilitySameText(priorNode.semanticHelp, node.semanticHelp) ||
                    ((prior.semanticState ^ current.semanticState) & valueStateMask) != 0 ||
                    prior.semanticLevel != current.semanticLevel ||
                    prior.tabSelected != current.tabSelected || prior.isReadOnly != current.isReadOnly ||
                    prior.pointerControlMinimum != current.pointerControlMinimum ||
                    prior.pointerControlMaximum != current.pointerControlMaximum ||
                    prior.scrollProjectionPresent != current.scrollProjectionPresent ||
                    prior.scrollRangePresent != current.scrollRangePresent ||
                    prior.scrollOffset != current.scrollOffset ||
                    prior.scrollMinimum != current.scrollMinimum ||
                    prior.scrollMaximum != current.scrollMaximum ||
                    prior.scrollContentExtent != current.scrollContentExtent ||
                    prior.scrollViewportExtent != current.scrollViewportExtent ||
                    prior.isInteractive != current.isInteractive) {
                    [valueChanges addObject:action];
                }
            }
            action.identityKey = key;
            action.node = (CJGuiInternalComposableSceneNode *)node;
            [action.semanticChildren removeAllObjects];
            // Tree row parent keys are logical, not layout indices. Missing
            // virtual ancestors remain under the outline until revealed.
            if (node.node.semanticRole == 5 && node.semanticParentRowKey.length > 0) {
                CJGuiInternalComposableAccessibilityAction *outline = nil;
                for (NSInteger depth = (NSInteger)ancestors.count - 1; depth >= 0; depth--) {
                    id candidate = ancestors[(NSUInteger)depth];
                    if (candidate == [NSNull null]) continue;
                    CJGuiInternalComposableAccessibilityAction *ancestor = candidate;
                    id<CjguiMacAccessibilityNode> ancestorNode = (id<CjguiMacAccessibilityNode>)ancestor.node;
                    if (ancestorNode.node.semanticRole == 4) {
                        outline = ancestor;
                        break;
                    }
                }
                if (outline) {
                    NSString *parentKey = [NSString stringWithFormat:@"%@/%@", outline.identityKey, node.semanticParentRowKey];
                    parent = rows[parentKey] ?: outline;
                }
            }
            if (node.node.semanticRole == 5 && node.semanticRowKey.length > 0) {
                CJGuiInternalComposableAccessibilityAction *outline = nil;
                for (NSInteger depth = (NSInteger)ancestors.count - 1; depth >= 0; depth--) {
                    id candidate = ancestors[(NSUInteger)depth];
                    if (candidate == [NSNull null]) continue;
                    CJGuiInternalComposableAccessibilityAction *ancestor = candidate;
                    id<CjguiMacAccessibilityNode> ancestorNode = (id<CjguiMacAccessibilityNode>)ancestor.node;
                    if (ancestorNode.node.semanticRole == 4) {
                        outline = ancestor;
                        break;
                    }
                }
                if (outline) rows[[NSString stringWithFormat:@"%@/%@", outline.identityKey, node.semanticRowKey]] = action;
            }
            [previousParents addObject:action.semanticParent ?: NSNull.null];
            action.semanticParent = parent;
            if (node.node.semanticRole != 5 && node.semanticRowKey.length > 0) {
                NSString *semanticKey = node.semanticRowKey;
                actionsBySemanticKey[semanticKey] = actionsBySemanticKey[semanticKey] ? NSNull.null : action;
            }
            nextByKey[key] = action;
            [next addObject:action];
        }
        NSUInteger subtree = node.node.effectGroupSubtreeCount;
        if (subtree > 1 && subtree <= nodes.count - index) {
            [ends addObject:@(index + subtree)];
            [ancestors addObject:next.count > 0 && next.lastObject.node == (CJGuiInternalComposableSceneNode *)node ? next.lastObject :
                (parent ?: (id)[NSNull null])];
        }
        index++;
    }
    NSMutableArray<CjguiMacAXPopupFact *> *popups = [NSMutableArray array];
    for (NSUInteger i = 0; i < next.count; i++) {
        CJGuiInternalComposableAccessibilityAction *action = next[i];
        id<CjguiMacAccessibilityNode> node = (id<CjguiMacAccessibilityNode>)action.node;
        uint32_t role = node.node.semanticRole;
        // Existing row keys carry the same semanticKey / semanticParentKey
        // transport for popups; tree row resolution remains outline-local.
        if (role != 5 && node.semanticParentRowKey.length > 0) {
            id owner = actionsBySemanticKey[node.semanticParentRowKey];
            if (owner && owner != NSNull.null) {
                id<CjguiMacAccessibilityNode> ownerNode = (id)((CJGuiInternalComposableAccessibilityAction *)owner).node;
                // A dialog may be opened by an ordinary action or a menu
                // item. Descendants can explicitly attach to a popup root.
                if (CjguiAccessibilityIsPopupContainer(role) ||
                    CjguiAccessibilityIsPopupContainer(ownerNode.node.semanticRole)) {
                    id ancestor = owner;
                    while (ancestor && ancestor != action) ancestor = [ancestor semanticParent];
                    if (!ancestor) action.semanticParent = owner;
                }
            }
        }
        CJGuiInternalComposableAccessibilityAction *parent = action.semanticParent;
        if (previousParents[i] != (parent ?: (id)NSNull.null)) structureChanged = YES;
        if (parent) [parent.semanticChildren addObject:action];
        else [roots addObject:action];

        const uint32_t expanded = CjguiAXExpandable | CjguiAXExpanded;
        BOOL isExpanded = CjguiAccessibilityIsPopupOpener(role) && (node.node.semanticState & expanded) == expanded;
        if (node.semanticRowKey.length > 0 && node.semanticLabel.length > 0 &&
            (isExpanded || CjguiAccessibilityIsPopupContainer(role))) {
            CjguiMacAXPopupFact *fact = [CjguiMacAXPopupFact new];
            fact.action = action;
            fact.parent = parent;
            fact.key = node.semanticRowKey;
            fact.label = node.semanticLabel;
            fact.role = role;
            [popups addObject:fact];
        }
    }
    if (next.count != _actions.count) structureChanged = YES;
    if (!structureChanged) {
        for (NSUInteger i = 0; i < next.count; i++) {
            if (next[i] != _actions[i]) { structureChanged = YES; break; }
        }
    }
    for (CJGuiInternalComposableAccessibilityAction *old in _actions) {
        if (nextByKey[old.identityKey] != old) {
            if ([old isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) {
                [(CJGuiInternalComposableAccessibilityScrollAreaView *)old cancelScrollGesture];
                [(CJGuiInternalComposableAccessibilityScrollAreaView *)old removeFromSuperview];
            }
            old.node = nil;
            old.semanticParent = nil;
            [old.semanticChildren removeAllObjects];
        }
    }
    _actionsByIdentity = nextByKey;
    _actions = next;
    _roots = roots;
    // The scroll proxy exists only as the platform scroll surface for an
    // accepted viewport; mouse input and drawing stay with the overlay.
    for (id action in next) {
        if (![action isKindOfClass:[CJGuiInternalComposableAccessibilityScrollAreaView class]]) continue;
        CJGuiInternalComposableAccessibilityScrollAreaView *area =
            (CJGuiInternalComposableAccessibilityScrollAreaView *)action;
        if (area.superview != host) {
            [host addSubview:area positioned:NSWindowBelow relativeTo:nil];
        }
        [area syncAcceptedScrollFacts];
    }
    if ([self queuePopupTransition:popups]) {
        if (!_popupValueChanges) _popupValueChanges = [NSMutableOrderedSet orderedSet];
        [_popupValueChanges addObjectsFromArray:valueChanges];
        return;
    }
    if (structureChanged) [self postNotification:NSAccessibilityLayoutChangedNotification target:host userInfo:nil];
    for (CJGuiInternalComposableAccessibilityAction *action in valueChanges) [self postValueChangedForAction:action];
}
- (CJGuiInternalComposableAccessibilityAction *)actionForNode:(id<CjguiMacAccessibilityNode>)node {
    id<CjguiMacAccessibilityNode> live = [self.host accessibilityLiveNodeForNode:node];
    if (!live) return nil;
    for (CJGuiInternalComposableAccessibilityAction *action in _actions) {
        if ((id<CjguiMacAccessibilityNode>)action.node == live) return action;
    }
    return nil;
}
- (void)postValueChangedForNode:(id<CjguiMacAccessibilityNode>)node {
    CJGuiInternalComposableAccessibilityAction *action = [self actionForNode:node];
    if (action) [self postValueChangedForAction:action];
}

- (void)postSelectionChangedForNode:(id<CjguiMacAccessibilityNode>)node {
    [self postNotification:NSAccessibilitySelectedTextChangedNotification target:[self actionForNode:node] userInfo:nil];
}

- (void)postFocusChangedForNode:(id<CjguiMacAccessibilityNode>)node {
    if (_insidePopupActivationFocus || _popupNotificationPending) return;
    CJGuiInternalComposableAccessibilityAction *action = [self actionForNode:node];
    if (node && !action) return;
    if (![self popupFocusMatches:action]) return;
    id target = action ?: (id)self.host;
    if (getenv("CJGUI_AX_FOCUS_TRACE"))
        fprintf(stderr, "CJGUI_AX_FOCUS node=%llu action=%s\n",
                (unsigned long long)(node ? node.node.nodeId : 0),
                _lastNotifiedFocusElement == target ? "coalesced" : "posted");
    [self publishFocus:target];
}

- (void)performPopupActivationFocus:(void (^)(void))focus {
    BOOL alreadyFocusing = _insidePopupActivationFocus;
    _insidePopupActivationFocus = YES;
    @try { focus(); }
    @finally { _insidePopupActivationFocus = alreadyFocusing; }
}
@end
