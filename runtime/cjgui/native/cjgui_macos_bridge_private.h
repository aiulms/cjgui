#pragma once

#import "cjgui_macos_native_private.h"
#include <stdbool.h>
#include <stdint.h>

#if defined(__APPLE__)
#import <Metal/Metal.h>

CJGUI_MACOS_NATIVE_PRIVATE void CjguiNativeBridgeReadDeviceForProgram(
    uint64_t deviceToken, id<MTLDevice> __strong *device);
#endif

CJGUI_MACOS_NATIVE_PRIVATE bool CjguiNativeBridgeDeviceHasProgram(uint64_t token);
