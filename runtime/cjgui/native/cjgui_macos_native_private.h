#pragma once

// The package links the macOS modules as separate archive members. Direct
// white-box fixtures compile the same implementation into their own unit.
#if defined(CJGUI_MACOS_SEPARATE_NATIVE_MODULES)
#define CJGUI_MACOS_NATIVE_PRIVATE __attribute__((visibility("hidden")))
#else
#define CJGUI_MACOS_NATIVE_PRIVATE static
#endif

enum { CjguiMacNativeSessionCapacity = 4 };
