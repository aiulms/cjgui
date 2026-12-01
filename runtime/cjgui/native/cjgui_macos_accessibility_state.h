#pragma once

#import <Foundation/Foundation.h>

@class CJGuiInternalComposableAccessibilityAction;

__attribute__((visibility("hidden")))
@interface CjguiMacAccessibilityProjection : NSObject
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *actions;
@property(nonatomic, readonly) NSDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *actionsByIdentity;
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *roots;
- (void)publishActions:(NSArray<CJGuiInternalComposableAccessibilityAction *> *)actions
            byIdentity:(NSDictionary<NSString *, CJGuiInternalComposableAccessibilityAction *> *)actionsByIdentity
                 roots:(NSArray<CJGuiInternalComposableAccessibilityAction *> *)roots;
@end
