#pragma once

#import <AppKit/AppKit.h>
#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"

@class CJGuiInternalComposableSceneNode, CJGuiInternalComposableSceneOverlay;
@class CJGuiInternalComposableAccessibilityProxyScroller;

// Shared with the Cangjie scene declaration. These values travel in the
// existing semanticRole field without changing the renderer node layout.
enum {
    CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON = 8,
    CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON = 9,
    CJGUI_COMPOSABLE_UI_SEMANTIC_MENU = 10,
    CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM = 11,
    CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG = 12,
    CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE = CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG
};
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAccessibilityIsPopupControl(uint32_t role);

// The AX graph reads accepted node facts through this interface. The scene
// and its editable TextKit objects remain owned by the renderer.
@protocol CjguiMacAccessibilityNode <NSObject>
@property(nonatomic, readonly) CjguiInternalRendererComposableNode node;
@property(nonatomic, readonly) NSString *label;
@property(nonatomic, readonly) NSString *value;
@property(nonatomic, readonly) NSString *semanticId;
@property(nonatomic, readonly) NSString *semanticBindingKey;
@property(nonatomic, readonly) NSString *semanticRowKey;
@property(nonatomic, readonly) NSString *semanticParentRowKey;
@property(nonatomic, readonly) NSString *semanticLabel;
@property(nonatomic, readonly) NSString *semanticHelp;
@end

@protocol CjguiMacAccessibilityHost <NSObject>
@property(nonatomic, readonly) NSArray<id<CjguiMacAccessibilityNode>> *accessibilityAcceptedNodes;
- (BOOL)accessibilityProviderIsCurrent:(id)provider identityKey:(NSString *)identityKey;
- (id<CjguiMacAccessibilityNode>)accessibilityLiveNodeForNode:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityNodeIsActionable:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityNodeIsInCurrentScope:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityNodeIsFocused:(id<CjguiMacAccessibilityNode>)node;
- (NSString *)accessibilityCurrentTextForNode:(id<CjguiMacAccessibilityNode>)node;
- (NSRange)accessibilityNativeSelectedRange;
- (NSRect)accessibilityLocalRectForNode:(id<CjguiMacAccessibilityNode>)node;
- (NSRect)accessibilityLocalClipForNode:(id<CjguiMacAccessibilityNode>)node;
- (void)accessibilityFocusNode:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityPerformPressForNode:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityAdjustSliderForNode:(id<CjguiMacAccessibilityNode>)node increment:(BOOL)increment;
- (BOOL)accessibilityScrollNodeByPage:(id<CjguiMacAccessibilityNode>)node direction:(NSInteger)direction;
- (BOOL)accessibilitySetScrollBarFraction:(id)fraction forNode:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityScrollNodeIsAdmitted:(id<CjguiMacAccessibilityNode>)node;
- (BOOL)accessibilityEnqueueScrollDelta:(double)delta forNode:(id<CjguiMacAccessibilityNode>)node;
- (void)accessibilitySetValue:(id)value forNode:(id<CjguiMacAccessibilityNode>)node;
- (void)accessibilitySetSelectedTextRange:(NSRange)range forNode:(id<CjguiMacAccessibilityNode>)node;
#ifdef CJGUI_INTERNAL_TESTING
- (void)recordAccessibilityNotification;
#endif
@end

// The renderer and its existing white-box consumers inspect these providers.
// Mutating a provider's identity and graph links belongs to the AX owner.
@interface CJGuiInternalComposableAccessibilityAction : NSAccessibilityElement
@property(nonatomic, strong, readonly) CJGuiInternalComposableSceneNode *node;
- (instancetype)initWithOverlay:(CJGuiInternalComposableSceneOverlay *)overlay
                           node:(CJGuiInternalComposableSceneNode *)node;
@end

@interface CJGuiInternalComposableAccessibilityScrollAreaView : NSScrollView
- (void)cancelScrollGesture;
- (void)syncAcceptedScrollFacts;
- (void)notifyScrollValueChanged;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) BOOL syncingAcceptedScroll;
- (void)proxyBoundsDidChange:(NSNotification *)notification;
#endif
@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableNodeIsAccessibilityElement(id<CjguiMacAccessibilityNode> node);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAccessibilitySameText(NSString *left, NSString *right);

__attribute__((visibility("hidden")))
@interface CjguiMacAccessibilityProjection : NSObject
- (instancetype)initWithHost:(NSView<CjguiMacAccessibilityHost> *)host;
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *actions;
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *roots;
- (void)reconcile;
- (BOOL)containsProvider:(id)provider identityKey:(NSString *)identityKey;
- (id)focusedElement;
- (CJGuiInternalComposableAccessibilityAction *)actionForNode:(id<CjguiMacAccessibilityNode>)node;
- (void)postValueChangedForNode:(id<CjguiMacAccessibilityNode>)node;
- (void)postSelectionChangedForNode:(id<CjguiMacAccessibilityNode>)node;
- (void)postFocusChangedForNode:(id<CjguiMacAccessibilityNode>)node;
- (void)performPopupActivationFocus:(void (^)(void))focus;
- (void)noteDirectPopupActivationForNode:(id<CjguiMacAccessibilityNode>)node;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, copy) void (^notificationObserver)(id target, NSAccessibilityNotificationName name,
                                                        NSDictionary *userInfo);
#endif
@end
