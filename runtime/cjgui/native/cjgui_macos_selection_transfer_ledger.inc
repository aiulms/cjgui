// Bounded transfer identity and legal transition ledger.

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
    uint64_t generation = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session - 1],
        memory_order_acquire);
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
    uint64_t generation = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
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

static CjguiInternalRendererStatus CjguiSelectionTransferBeginFinalizingWithPrecheck(
    uint64_t session, uint64_t transferId, BOOL independentInstall);

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_publish_pending(
    uint64_t session, uint64_t transferId) {
    return CjguiSelectionTransferTransition(session, transferId,
        CJGUI_SELECTION_TRANSFER_PREPARING, CJGUI_SELECTION_TRANSFER_PENDING, YES);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_begin_finalizing(
    uint64_t session, uint64_t transferId) {
#ifdef CJGUI_INTERNAL_TESTING
    // Split finalization is retained only as a state-machine test seam.
    // Production must use install_b so FINALIZING cannot span an event turn.
    return CjguiSelectionTransferBeginFinalizingWithPrecheck(session, transferId, NO);
#else
    (void)session;
    (void)transferId;
    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#endif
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
