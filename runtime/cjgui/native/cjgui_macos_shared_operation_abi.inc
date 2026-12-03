// ---- ABI: legacy shared-operation projection ----

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_operation(uint64_t session,
                                                   uint32_t visibleRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_configure_shared_operation(session, visibleRecordCount);
        });
        return status;
    }
    if (visibleRecordCount == 0 || visibleRecordCount > 8) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED
                   : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    CJGuiInternalSharedOperationOverlay *overlay = ctx.sharedOperationOverlay;
    if (!overlay) {
        overlay = [[CJGuiInternalSharedOperationOverlay alloc] initWithFrame:ctx.view.bounds
                                                                       session:ctx];
        if (!overlay) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [ctx.view addSubview:overlay];
        ctx.sharedOperationOverlay = overlay;
        [ctx.window makeFirstResponder:overlay];
    }
    [overlay setRecordCountForProjection:visibleRecordCount];
    CjguiInternalRendererSharedOperationState initialState = {0};
    initialState.selectedRecordIndex = UINT32_MAX;
    initialState.recordCount = visibleRecordCount;
    initialState.viewportStart = 0;
    initialState.totalRecordCount = visibleRecordCount;
    [overlay setProjectionState:initialState];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_title(uint64_t session,
                                                    uint32_t recordIndex,
                                                    const char *title) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_shared_operation_title(session, recordIndex, title);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.sharedOperationOverlay || recordIndex >= ctx.sharedOperationOverlay.recordCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    NSString *copiedTitle = title ? [NSString stringWithUTF8String:title] : nil;
    [ctx.sharedOperationOverlay setTitle:copiedTitle atIndex:recordIndex];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_state(
    uint64_t session,
    const CjguiInternalRendererSharedOperationState *state) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_shared_operation_state(session, state);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.sharedOperationOverlay || !state ||
        state->recordCount != ctx.sharedOperationOverlay.recordCount ||
        state->totalRecordCount < state->recordCount ||
        state->totalRecordCount == 0 ||
        state->viewportStart > state->totalRecordCount - state->recordCount ||
        state->selectedRecordIndex != UINT32_MAX &&
            state->selectedRecordIndex >= state->recordCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    [ctx.sharedOperationOverlay setProjectionState:*state];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiConfigureSharedFormOnMain(uint64_t session, uint32_t fieldCount) {
    if (fieldCount == 0 || fieldCount > 8) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay) {
        overlay = [[CJGuiInternalSharedEditingFormOverlay alloc] initWithFrame:ctx.view.bounds session:ctx];
        if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [ctx.view addSubview:overlay];
        ctx.sharedEditingFormOverlay = overlay;
    }
    [ctx.window setTitle:@"CJGUI Shared Editing Form"];
    [overlay setFieldCountForProjection:fieldCount];
    [overlay setCollectionEnabled:NO visibleRecordCount:0];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiConfigureSharedCollectionFormOnMain(uint64_t session, uint32_t fieldCount, uint32_t visibleRecordCount) {
    if (visibleRecordCount > 8) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiInternalRendererStatus status = CjguiConfigureSharedFormOnMain(session, fieldCount);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    [ctx.window setTitle:@"CJGUI Collection Editor"];
    [overlay setCollectionEnabled:YES visibleRecordCount:visibleRecordCount];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_form(uint64_t session, uint32_t fieldCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = CjguiConfigureSharedFormOnMain(session, fieldCount); });
        return status;
    }
    return CjguiConfigureSharedFormOnMain(session, fieldCount);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_collection_form(
    uint64_t session, uint32_t fieldCount, uint32_t visibleRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = CjguiConfigureSharedCollectionFormOnMain(session, fieldCount, visibleRecordCount); });
        return status;
    }
    return CjguiConfigureSharedCollectionFormOnMain(session, fieldCount, visibleRecordCount);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_row(
    uint64_t session, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_collection_row(session, rowIndex, title, isSelected, viewportStart, totalRecordCount); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || !overlay.collectionEnabled || rowIndex >= overlay.collectionRowCount || totalRecordCount < overlay.collectionRowCount || viewportStart > totalRecordCount - overlay.collectionRowCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    NSString *copiedTitle = title ? [NSString stringWithUTF8String:title] : @"未命名记录";
    [overlay setCollectionRowAtIndex:rowIndex title:copiedTitle selected:isSelected != 0 viewportStart:viewportStart totalRecordCount:totalRecordCount];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_filter(uint64_t session, const char *filterText) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_collection_filter(session, filterText); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || !overlay.collectionEnabled) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    [overlay setCollectionFilter:(filterText ? [NSString stringWithUTF8String:filterText] : @"")];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_field(
    uint64_t session, uint32_t fieldIndex, const char *label, const char *draftText,
    const char *validationError, uint32_t editorKind, uint8_t isFocused,
    uint32_t selectionStart, uint32_t selectionEnd) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_form_field(session, fieldIndex, label, draftText, validationError, editorKind, isFocused, selectionStart, selectionEnd); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || fieldIndex >= overlay.fieldCount) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    NSString *copiedLabel = label ? [NSString stringWithUTF8String:label] : @"字段";
    NSString *copiedDraft = draftText ? [NSString stringWithUTF8String:draftText] : @"";
    NSString *copiedError = validationError ? [NSString stringWithUTF8String:validationError] : @"";
    [overlay setFieldAtIndex:fieldIndex label:copiedLabel draftText:copiedDraft error:copiedError editorKind:editorKind focused:isFocused != 0 selectionStart:selectionStart selectionEnd:selectionEnd];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_status(uint64_t session, const char *statusText) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_form_status(session, statusText); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!ctx.sharedEditingFormOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    [ctx.sharedEditingFormOverlay setStatus:(statusText ? [NSString stringWithUTF8String:statusText] : @"")];
    return CJGUI_INTERNAL_RENDERER_OK;
}

const char *cjgui_internal_renderer_form_event_text(uint64_t session) {
    pthread_once(&gCjguiFormTextBorrowOnce, CjguiCreateFormTextBorrowKey);
    if (!gCjguiFormTextBorrowKeyValid) return "";
    CFDataRef retained = NULL;
    if (session && session <= kCjguiSessionCapacity) {
        NSUInteger index = (NSUInteger)(session - 1);
        pthread_mutex_lock(&gCjguiFormTextSnapshotLock);
        uint64_t live = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
        NSData *stable = live && gCjguiFormTextSnapshotGenerations[index] == live
            ? gCjguiFormTextSnapshots[index] : nil;
        if (stable.length) retained = (CFDataRef)CFRetain((__bridge CFDataRef)stable);
        pthread_mutex_unlock(&gCjguiFormTextSnapshotLock);
    }
    CFDataRef prior = (CFDataRef)pthread_getspecific(gCjguiFormTextBorrowKey);
    if (pthread_setspecific(gCjguiFormTextBorrowKey, retained) != 0) {
        if (retained) CFRelease(retained);
        return "";
    }
    if (prior) CFRelease(prior);
    return retained ? (const char *)CFDataGetBytePtr(retained) : "";
}

const char *cjgui_internal_renderer_data_transfer_event_format(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *format = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            format = cjgui_internal_renderer_data_transfer_event_format(session);
        });
        return format;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedFormat : "";
}

const char *cjgui_internal_renderer_data_transfer_event_source_kind(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *kind = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            kind = cjgui_internal_renderer_data_transfer_event_source_kind(session);
        });
        return kind;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceKind : "";
}

const char *cjgui_internal_renderer_data_transfer_event_source_identity(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *identity = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            identity = cjgui_internal_renderer_data_transfer_event_source_identity(session);
        });
        return identity;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceIdentity : "";
}

int64_t cjgui_internal_renderer_data_transfer_event_source_id(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return -1;
        __block int64_t sourceId = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            sourceId = cjgui_internal_renderer_data_transfer_event_source_id(session);
        });
        return sourceId;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceId : -1;
}

int64_t cjgui_internal_renderer_data_transfer_event_expected_owner_version(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return -1;
        __block int64_t version = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            version = cjgui_internal_renderer_data_transfer_event_expected_owner_version(session);
        });
        return version;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedExpectedOwnerVersion : -1;
}

uint64_t cjgui_internal_renderer_data_transfer_event_delivery_ordinal(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return 0;
        __block uint64_t ordinal = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            ordinal = cjgui_internal_renderer_data_transfer_event_delivery_ordinal(session);
        });
        return ordinal;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedDeliveryOrdinal : 0;
}

uint32_t cjgui_internal_renderer_data_transfer_event_binary_size(uint64_t session, uint64_t eventId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return 0;
        __block uint32_t length = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            length = cjgui_internal_renderer_data_transfer_event_binary_size(session, eventId);
        });
        return length;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return [ctx.transfers pumpedLengthForEvent:eventId];
}

CjguiInternalRendererStatus cjgui_internal_renderer_copy_data_transfer_event_binary(
    uint64_t session, uint64_t eventId, uint8_t *outBytes, uint32_t capacity) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_copy_data_transfer_event_binary(session, eventId, outBytes, capacity);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    return [ctx.transfers copyPumpedEvent:eventId bytes:outBytes capacity:capacity];
}
