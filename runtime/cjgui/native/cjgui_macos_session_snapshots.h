#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import <Foundation/Foundation.h>

// The scheduler shares a bounded process-wide table across up to four windows.
enum { kCjguiSessionCapacity = CjguiMacNativeSessionCapacity, CjguiSystemWindowSnapshotWordCount = 11 };

// The host's authoritative lifetime word, acquired by every detached reader.
// The caller has validated the zero-based slot.
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiReadLiveSessionGeneration(NSUInteger index);

typedef struct {
    CjguiInternalRendererComposableDisplayProgress progress;
    CjguiInternalRendererDiagnosticWorkload workload;
    CjguiInternalRendererDiagnosticTiming timing;
} CjguiDiagnosticScalarValues;

// Host captures AppKit facts on main. The snapshot owner copies the values and
// fences that copy against slot reuse under its own lock.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreWindowBackgroundSnapshot(NSUInteger index, uint64_t generation,
    const CjguiInternalRendererWindowBackgroundSnapshot *value);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreViewportSnapshot(NSUInteger index, uint64_t generation,
    const CjguiInternalRendererViewport *value, const uint64_t *systemWindowWords);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreDiagnosticScalarSnapshot(NSUInteger index, uint64_t generation,
    const CjguiDiagnosticScalarValues *value);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearWindowBackgroundSnapshotForSlot(NSUInteger index,
    uint64_t expectedGeneration);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearViewportSnapshotForSlot(NSUInteger index,
    uint64_t expectedGeneration);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiReadWindowBackgroundSnapshot(uint64_t session,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiReadViewportSnapshot(uint64_t session,
    CjguiInternalRendererViewport *outViewport);

// The public window getter has validated index and cleared outWords. Its
// main-thread sampling runs before this detached read.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopySystemWindowSnapshot(NSUInteger index,
    uint64_t *outWords);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiStoredViewportHasDifferentResize(NSUInteger index,
    uint64_t generation, uint64_t resize);
