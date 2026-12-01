#pragma once

#import "cjgui_macos_session_snapshots.h"

CJGUI_MACOS_NATIVE_PRIVATE void CjguiInitializeSelectionTransferSlot(NSUInteger index, uint64_t generation);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiRetireSelectionTransferSlot(NSUInteger index, uint64_t expectedGeneration);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiSelectionTransferCellState(uint64_t session, uint64_t transferId,
    uint32_t *outState, uint8_t *outCancelled);

// The main-thread host verifies the active input graph before asking the
// ledger to enter Finalizing or record a successful restoration.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiEnterSelectionTransferFinalizing(uint64_t session,
    uint64_t transferId);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiSelectionTransferProveRestored(uint64_t session, uint64_t transferId);

// The host still applies or restores the actual AppKit state. A cancelled
// installation restores it synchronously under the same decision lock so
// input cannot be admitted between restoration and the terminal release.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiFinalizeInstalledSelectionTransfer(uint64_t session, uint64_t transferId,
    void (^restore)(void), uint64_t *outBeforeNs, uint64_t *outAfterNs);

// Only the main-thread present transaction calls these after winning the
// right to publish this session's terminal decision.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiCommitPresentedSelectionTransfer(uint64_t session,
    CjguiInternalSelectionTransferReceipt receipt);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiAbortPresentedSelectionTransfer(uint64_t session);
