#import "cjgui_macos_selection_transfer_ledger.h"
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

// Selection transfer has one fixed atomic decision cell per native session.
// The small slot lock protects only its scalar tag/reference metadata; the
// decision itself remains one acquire/release word shared with input admission.
enum { kCjguiSelectionTransferCancelBit = 1u << 8 };
typedef struct CjguiSelectionTransferCell {
    atomic_flag metadataLock;
    uint64_t sessionGeneration;
    uint64_t transferId;
    _Atomic(uint64_t) decision;
    uint32_t references;
    BOOL terminalCreateRefusalRecorded;
    BOOL installedProof; // Set only by exact main-thread B readback, before the terminal CAS.
    BOOL restoredProof; // Exact A readback, required before reopening input after installation.
    CjguiInternalSelectionTransferReceipt candidateSceneReceipt; // Immutable actual terminal; no AppKit read on ACK.
} CjguiSelectionTransferCell;
static CjguiSelectionTransferCell gCjguiSelectionTransferCells[kCjguiSessionCapacity] = {
    {.metadataLock = ATOMIC_FLAG_INIT}, {.metadataLock = ATOMIC_FLAG_INIT},
    {.metadataLock = ATOMIC_FLAG_INIT}, {.metadataLock = ATOMIC_FLAG_INIT},
};
static _Atomic(uint64_t) gCjguiNextSelectionTransferId = 1;

static void CjguiLockSelectionTransferCell(CjguiSelectionTransferCell *cell) {
    while (atomic_flag_test_and_set_explicit(&cell->metadataLock, memory_order_acquire)) { }
}

static void CjguiUnlockSelectionTransferCell(CjguiSelectionTransferCell *cell) {
    atomic_flag_clear_explicit(&cell->metadataLock, memory_order_release);
}

static uint32_t CjguiSelectionTransferStateOf(uint64_t word) {
    return (uint32_t)(word & 0xffu);
}

static uint8_t CjguiSelectionTransferCancelled(uint64_t word) {
    return (word & kCjguiSelectionTransferCancelBit) != 0 ? 1u : 0u;
}

static BOOL CjguiSelectionTransferCellMatchesLocked(CjguiSelectionTransferCell *cell,
    uint64_t session, uint64_t transferId) {
    if (!cell || !session || session > kCjguiSessionCapacity || !transferId) return NO;
    uint64_t generation = CjguiReadLiveSessionGeneration(session - 1);
    return generation && cell->sessionGeneration == generation && cell->transferId == transferId;
}

static uint64_t CjguiNextSelectionTransferId(void) {
    uint64_t value = atomic_load_explicit(&gCjguiNextSelectionTransferId, memory_order_relaxed);
    for (;;) {
        if (!value || value == UINT64_MAX) return 0;
        if (atomic_compare_exchange_weak_explicit(&gCjguiNextSelectionTransferId, &value, value + 1,
            memory_order_relaxed, memory_order_relaxed)) return value;
    }
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_create(
    uint64_t session, uint64_t *outTransferId) {
    if (outTransferId) *outTransferId = 0;
    if (!outTransferId || !session || session > kCjguiSessionCapacity)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t generation = CjguiReadLiveSessionGeneration(index);
    if (!generation) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[index];
    CjguiLockSelectionTransferCell(cell);
    uint64_t oldWord = atomic_load_explicit(&cell->decision, memory_order_acquire);
    uint32_t oldState = CjguiSelectionTransferStateOf(oldWord);
    if (cell->sessionGeneration != generation || cell->references != 0 ||
        (oldState != CJGUI_SELECTION_TRANSFER_EMPTY && oldState != CJGUI_SELECTION_TRANSFER_COMMITTED &&
         oldState != CJGUI_SELECTION_TRANSFER_ABORTED)) {
        if (!cell->terminalCreateRefusalRecorded && cell->sessionGeneration == generation &&
            cell->references && (oldState == CJGUI_SELECTION_TRANSFER_COMMITTED ||
                oldState == CJGUI_SELECTION_TRANSFER_ABORTED) && getenv("CJGUI_TRACE_IME_PUMP")) {
            cell->terminalCreateRefusalRecorded = YES;
            fprintf(stderr, "CJGUI_SELECTION_CREATE_FIRST_TERMINAL_REFUSAL session=%llu generation=%llu transfer=%llu state=%u references=%u installed=%d restored=%d cancelled=%d\n",
                (unsigned long long)session, (unsigned long long)generation,
                (unsigned long long)cell->transferId, oldState, cell->references,
                cell->installedProof, cell->restoredProof, CjguiSelectionTransferCancelled(oldWord));
        }
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    uint64_t transferId = CjguiNextSelectionTransferId();
    if (!transferId) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    cell->transferId = transferId;
    cell->references = 2; // owner descriptor + native capsule
    cell->installedProof = NO;
    cell->restoredProof = NO;
    atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_PREPARING, memory_order_release);
    *outTransferId = transferId;
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiSelectionTransferTransition(uint64_t session,
    uint64_t transferId, uint32_t expectedState, uint32_t nextState, BOOL requireNoCancel) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    if (CjguiSelectionTransferStateOf(word) != expectedState ||
        (requireNoCancel && CjguiSelectionTransferCancelled(word))) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    atomic_store_explicit(&cell->decision, (word & kCjguiSelectionTransferCancelBit) | nextState,
        memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_publish_pending(
    uint64_t session, uint64_t transferId) {
    return CjguiSelectionTransferTransition(session, transferId,
        CJGUI_SELECTION_TRANSFER_PREPARING, CJGUI_SELECTION_TRANSFER_PENDING, YES);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_request_cancel(
    uint64_t session, uint64_t transferId) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    uint32_t state = CjguiSelectionTransferStateOf(word);
    if (state != CJGUI_SELECTION_TRANSFER_PENDING && state != CJGUI_SELECTION_TRANSFER_FINALIZING) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    atomic_fetch_or_explicit(&cell->decision, kCjguiSelectionTransferCancelBit, memory_order_acq_rel);
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_commit(
    uint64_t session, uint64_t transferId) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    BOOL valid = CjguiSelectionTransferCellMatchesLocked(cell, session, transferId) &&
        cell->installedProof && CjguiSelectionTransferStateOf(word) == CJGUI_SELECTION_TRANSFER_FINALIZING &&
        !CjguiSelectionTransferCancelled(word);
    if (valid) atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_COMMITTED, memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
    return valid ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_finish_abort(
    uint64_t session, uint64_t transferId) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    uint32_t state = CjguiSelectionTransferStateOf(word);
    if (state != CJGUI_SELECTION_TRANSFER_PENDING &&
        !((state == CJGUI_SELECTION_TRANSFER_FINALIZING || state == CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED)
          && cell->restoredProof)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    atomic_store_explicit(&cell->decision,
        (word & kCjguiSelectionTransferCancelBit) | CJGUI_SELECTION_TRANSFER_ABORTED,
        memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_recovery_blocked(
    uint64_t session, uint64_t transferId) {
    return CjguiSelectionTransferTransition(session, transferId,
        CJGUI_SELECTION_TRANSFER_FINALIZING, CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED, NO);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_state(
    uint64_t session, uint64_t transferId, uint32_t *outState, uint8_t *outCancelled,
    uint32_t *outReferences) {
    if (outState) *outState = CJGUI_SELECTION_TRANSFER_EMPTY;
    if (outCancelled) *outCancelled = 0;
    if (outReferences) *outReferences = 0;
    if (!outState || !outCancelled || !outReferences || !session ||
        session > kCjguiSessionCapacity || !transferId) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    *outState = CjguiSelectionTransferStateOf(word);
    *outCancelled = CjguiSelectionTransferCancelled(word);
    *outReferences = cell->references;
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_admit_input(
    uint64_t session, uint64_t transferId, uint32_t *outAdmission) {
    if (outAdmission) *outAdmission = CJGUI_SELECTION_INPUT_STALE;
    if (!outAdmission || !session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    uint32_t state = CjguiSelectionTransferStateOf(word);
    if (state == CJGUI_SELECTION_TRANSFER_PREPARING) {
        atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_ABORTED, memory_order_release);
        *outAdmission = CJGUI_SELECTION_INPUT_ALLOW;
    } else if (state == CJGUI_SELECTION_TRANSFER_PENDING) {
        atomic_store_explicit(&cell->decision,
            (word & kCjguiSelectionTransferCancelBit) | CJGUI_SELECTION_TRANSFER_ABORTED,
            memory_order_release);
        *outAdmission = CJGUI_SELECTION_INPUT_ALLOW;
    } else if (state == CJGUI_SELECTION_TRANSFER_FINALIZING) {
        atomic_fetch_or_explicit(&cell->decision, kCjguiSelectionTransferCancelBit, memory_order_acq_rel);
        *outAdmission = CJGUI_SELECTION_INPUT_RETAINED_CANCEL;
    } else if (state == CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED) {
        *outAdmission = CJGUI_SELECTION_INPUT_RECOVERY_BLOCKED;
    } else {
        *outAdmission = CJGUI_SELECTION_INPUT_ALLOW;
    }
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_retain(
    uint64_t session, uint64_t transferId) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId) || !cell->references ||
        cell->references == UINT32_MAX) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    cell->references += 1;
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_release(
    uint64_t session, uint64_t transferId) {
    if (!session || session > kCjguiSessionCapacity || !transferId)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId) || !cell->references) {
        CjguiUnlockSelectionTransferCell(cell);
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    cell->references -= 1;
    CjguiUnlockSelectionTransferCell(cell);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiSelectionTransferCellState(uint64_t session, uint64_t transferId,
    uint32_t *outState, uint8_t *outCancelled) {
    if (!session || session > kCjguiSessionCapacity || !transferId) return NO;
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (!CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) {
        CjguiUnlockSelectionTransferCell(cell);
        return NO;
    }
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    if (outState) *outState = CjguiSelectionTransferStateOf(word);
    if (outCancelled) *outCancelled = CjguiSelectionTransferCancelled(word);
    CjguiUnlockSelectionTransferCell(cell);
    return YES;
}

CjguiInternalRendererStatus cjgui_internal_renderer_candidate_selection_receipt(uint64_t session,
    uint64_t sceneVersion, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt) {
    if (!outReceipt) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outReceipt=(CjguiInternalSelectionTransferReceipt){0};
    if (!session || session>kCjguiSessionCapacity || !transferId) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSelectionTransferCell *cell=&gCjguiSelectionTransferCells[session-1];
    CjguiLockSelectionTransferCell(cell);
    BOOL matches=CjguiSelectionTransferCellMatchesLocked(cell,session,transferId) && cell->installedProof &&
        CjguiSelectionTransferStateOf(atomic_load_explicit(&cell->decision,memory_order_acquire))==CJGUI_SELECTION_TRANSFER_COMMITTED &&
        cell->candidateSceneReceipt.transferId==transferId && cell->candidateSceneReceipt.sceneVersion==sceneVersion;
    if (matches) *outReceipt=cell->candidateSceneReceipt;
    CjguiUnlockSelectionTransferCell(cell);
    return matches ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiInitializeSelectionTransferSlot(NSUInteger index, uint64_t generation) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[index];
    CjguiLockSelectionTransferCell(cell);
    cell->sessionGeneration = generation;
    cell->transferId = 0;
    cell->references = 0;
    cell->terminalCreateRefusalRecorded = NO;
    atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_EMPTY, memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiRetireSelectionTransferSlot(NSUInteger index, uint64_t expectedGeneration) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[index];
    CjguiLockSelectionTransferCell(cell);
    if (expectedGeneration && cell->sessionGeneration == expectedGeneration) {
        cell->sessionGeneration = 0;
        cell->transferId = 0;
        cell->references = 0;
        atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_EMPTY, memory_order_release);
    }
    CjguiUnlockSelectionTransferCell(cell);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiEnterSelectionTransferFinalizing(uint64_t session,
    uint64_t transferId) {
    return CjguiSelectionTransferTransition(session, transferId,
        CJGUI_SELECTION_TRANSFER_PENDING, CJGUI_SELECTION_TRANSFER_FINALIZING, YES);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiSelectionTransferProveRestored(uint64_t session, uint64_t transferId) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    if (CjguiSelectionTransferCellMatchesLocked(cell, session, transferId)) cell->restoredProof = YES;
    CjguiUnlockSelectionTransferCell(cell);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiFinalizeInstalledSelectionTransfer(uint64_t session, uint64_t transferId,
    void (^restore)(void), uint64_t *outBeforeNs, uint64_t *outAfterNs) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    uint64_t word = atomic_load_explicit(&cell->decision, memory_order_acquire);
    BOOL committed = CjguiSelectionTransferCellMatchesLocked(cell, session, transferId) &&
        CjguiSelectionTransferStateOf(word) == CJGUI_SELECTION_TRANSFER_FINALIZING &&
        !CjguiSelectionTransferCancelled(word);
    if (!committed) {
        restore();
        cell->restoredProof = YES;
    }
    if (outBeforeNs) *outBeforeNs = cjgui_internal_renderer_owner_clock_ns();
    atomic_store_explicit(&cell->decision,
        committed ? CJGUI_SELECTION_TRANSFER_COMMITTED : CJGUI_SELECTION_TRANSFER_ABORTED,
        memory_order_release);
    if (outAfterNs) *outAfterNs = cjgui_internal_renderer_owner_clock_ns();
    CjguiUnlockSelectionTransferCell(cell);
    return committed;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiCommitPresentedSelectionTransfer(uint64_t session,
    CjguiInternalSelectionTransferReceipt receipt) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    cell->installedProof = YES;
    cell->candidateSceneReceipt = receipt;
    atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_COMMITTED, memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAbortPresentedSelectionTransfer(uint64_t session) {
    CjguiSelectionTransferCell *cell = &gCjguiSelectionTransferCells[session - 1];
    CjguiLockSelectionTransferCell(cell);
    cell->restoredProof = YES;
    atomic_store_explicit(&cell->decision, CJGUI_SELECTION_TRANSFER_ABORTED, memory_order_release);
    CjguiUnlockSelectionTransferCell(cell);
}
