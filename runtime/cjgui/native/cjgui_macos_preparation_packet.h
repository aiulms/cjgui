#pragma once

#import <Foundation/Foundation.h>
#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"

enum { CjguiPreparedMenuItemStrings = 4 };

@interface CjguiOwnedPreparationOperation : NSObject
// The packet owns every byte reachable through this view until retirement.
@property(nonatomic, readonly) const CjguiInternalRendererPreparationOperation *wire;
@property(nonatomic, readonly) uint64_t byteCharge;
@end

typedef struct {
    CjguiInternalRendererStatus wireStatus;
    uint64_t bytes;
    BOOL capacityLimited;
} CjguiOwnedPreparationAdmission;

CJGUI_MACOS_NATIVE_PRIVATE CjguiOwnedPreparationOperation *CjguiCreateOwnedPreparationPacket(
    NSUInteger slot, const CjguiInternalRendererPreparationOperation *wire,
    CjguiOwnedPreparationAdmission *admission);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnedPreparationCapacity(NSUInteger slot);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnedPreparationCapacityBlocked(NSUInteger slot);
