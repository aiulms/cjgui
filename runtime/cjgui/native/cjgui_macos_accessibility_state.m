#import "cjgui_macos_accessibility_state.h"

// The accepted AX graph is per overlay. Identities and their children are
// published on AppKit main after retired scroll adapters have been removed.
@implementation CjguiMacAccessibilityProjection
- (instancetype)init {
    self = [super init];
    if (self) {
        _actions = @[];
        _actionsByIdentity = @{};
        _roots = @[];
    }
    return self;
}

- (void)publishActions:(NSArray<CJGuiInternalComposableAccessibilityAction *> *)actions
            byIdentity:(NSDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *)actionsByIdentity
                 roots:(NSArray<CJGuiInternalComposableAccessibilityAction *> *)roots {
    _actionsByIdentity = actionsByIdentity;
    _actions = actions;
    _roots = roots;
}
@end
