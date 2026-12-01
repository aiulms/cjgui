#pragma once

#import "cjgui_macos_session_snapshots.h"

@class CJGuiInternalQueuedInteraction;

// Owns coordinate epoch and the generation-fenced observations copied from
// AppKit delivery and the Cangjie consumer. No session or view is borrowed by
// any detached reader. The host brackets generation publication with the two
// per-slot epoch calls so readers cannot use a previous slot occupant.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearPointerBeginOriginsForSlot(NSUInteger index);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiRetainPointerBeginOrigin(uint64_t session,
    CjguiInternalRendererPointerBeginOrigin origin);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnerConsumedPointerGeometryForSlot(NSUInteger index);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnerConsumedPointerGeometry(uint64_t session);
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiCurrentNativeThreadId(void);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishConsumedActivationPrefix(uint64_t session, uint64_t generation,
    CjguiInternalActivationPrefix prefix);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTakeOwnerConsumedActivationPrefix(
    uint64_t session, CjguiInternalActivationPrefix *outPrefix);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishOwnerConsumedPointerGeometry(uint64_t session,
    uint64_t sessionGeneration, uint64_t ownerThreadId,
    CjguiInternalRendererPointerEventGeometry geometry);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiReadOwnerConsumedPointerGeometry(uint64_t session,
    CjguiInternalRendererPointerEventGeometry *outGeometry);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPointerStreamPhase(uint32_t phase);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedPointerStream(uint64_t session);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearPointerStreamSnapshotsForSlot(NSUInteger index);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedPointerStream(uint64_t session, uint64_t generation,
    CJGuiInternalQueuedInteraction *interaction);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedInputProvenance(uint64_t session);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedInputProvenance(uint64_t session, uint64_t generation,
    CJGuiInternalQueuedInteraction *interaction, BOOL commandBranchValid);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetMainPumpedPointerCoordinateLifetime(uint64_t session,
    uint64_t sessionGeneration);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiStoreMainPumpedPointerCoordinateLifetime(uint64_t session,
    uint64_t sessionGeneration, CJGuiInternalQueuedInteraction *interaction);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAdvanceCoordinateLifetimeEpoch(uint64_t sessionToken,
    uint64_t sessionGeneration, uint64_t *outNext);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiInvalidateCoordinateLifetimeEpoch(uint64_t sessionToken,
    uint64_t sessionGeneration);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiResetCoordinateLifetimeForSlot(NSUInteger index);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiPublishCoordinateLifetimeForSlot(NSUInteger index);
