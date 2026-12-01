// Document URL intake and window-scoped file panel request table.

static CjguiInternalFileChoiceStatus CjguiEncodeLocalFileURLPath(NSURL *url, NSData **outBytes) {
    if (![url isKindOfClass:NSURL.class] || !url.isFileURL ||
        (url.host.length > 0 && ![url.host isEqualToString:@"localhost"])) {
        return CJGUI_FILE_CHOICE_INVALID_SELECTION;
    }
    NSString *path = url.path;
    if (!path.isAbsolutePath) return CJGUI_FILE_CHOICE_INVALID_SELECTION;
    if (path.length > CJGUI_FILE_CHOICE_PATH_CAPACITY) return CJGUI_FILE_CHOICE_PATH_TOO_LONG;
    NSData *bytes = [path dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (bytes.length == 0 || memchr(bytes.bytes, 0, bytes.length)) return CJGUI_FILE_CHOICE_INVALID_SELECTION;
    if (bytes.length > CJGUI_FILE_CHOICE_PATH_CAPACITY) return CJGUI_FILE_CHOICE_PATH_TOO_LONG;
    *outBytes = bytes;
    return CJGUI_FILE_CHOICE_SELECTED;
}

// AppKit owns admission and the application owner owns consumption. Sharing
// the existing owner wait lock makes a request visible even when enqueued
// before the owner samples its next work revision.
enum { CjguiDocumentOpenQueueCapacity = 32 };

typedef struct {
    int32_t result;
    uint8_t bytes[CJGUI_FILE_CHOICE_PATH_CAPACITY];
} CjguiDocumentOpenSlot;

static CjguiDocumentOpenSlot gCjguiDocumentOpenQueue[CjguiDocumentOpenQueueCapacity];
static uint32_t gCjguiDocumentOpenHead;
static uint32_t gCjguiDocumentOpenCount;
static BOOL gCjguiDocumentOpenOverflow;

static BOOL CjguiDocumentOpenPendingLocked(void) {
    return gCjguiDocumentOpenCount > 0 || gCjguiDocumentOpenOverflow;
}

uint8_t cjgui_internal_renderer_has_document_open_requests(void) {
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL pending = CjguiDocumentOpenPendingLocked();
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return pending ? 1u : 0u;
}

static void CjguiQueueDocumentOpenURLs(NSArray<NSURL *> *urls) {
    BOOL published = NO;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    for (NSURL *url in urls) {
        if (gCjguiDocumentOpenOverflow) break;
        if (gCjguiDocumentOpenCount == CjguiDocumentOpenQueueCapacity) {
            // Report one refusal after the accepted prefix. Later requests
            // stay in this overflow episode until the refusal is consumed.
            gCjguiDocumentOpenOverflow = YES;
            published = YES;
            break;
        }
        NSData *bytes = nil;
        CjguiInternalFileChoiceStatus status = CjguiEncodeLocalFileURLPath(url, &bytes);
        uint32_t index = (gCjguiDocumentOpenHead + gCjguiDocumentOpenCount) % CjguiDocumentOpenQueueCapacity;
        CjguiDocumentOpenSlot *slot = &gCjguiDocumentOpenQueue[index];
        if (status == CJGUI_FILE_CHOICE_SELECTED) {
            slot->result = (int32_t)bytes.length;
            memcpy(slot->bytes, bytes.bytes, bytes.length);
        } else {
            slot->result = status == CJGUI_FILE_CHOICE_PATH_TOO_LONG ? -3 : -1;
        }
        ++gCjguiDocumentOpenCount;
        published = YES;
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (published) cjgui_internal_renderer_owner_notify_work();
}

int32_t cjgui_internal_renderer_take_document_open_request(uint8_t *path, uint32_t capacity) {
    int32_t result = 0;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    if (gCjguiDocumentOpenCount > 0) {
        CjguiDocumentOpenSlot *slot = &gCjguiDocumentOpenQueue[gCjguiDocumentOpenHead];
        if (slot->result < 0 || (path && capacity >= (uint32_t)slot->result)) {
            result = slot->result;
            if (result > 0) {
                memcpy(path, slot->bytes, (uint32_t)result);
                memset(slot->bytes, 0, (uint32_t)result);
            }
            slot->result = 0;
            gCjguiDocumentOpenHead = (gCjguiDocumentOpenHead + 1) % CjguiDocumentOpenQueueCapacity;
            --gCjguiDocumentOpenCount;
        }
    } else if (gCjguiDocumentOpenOverflow) {
        result = -2;
        gCjguiDocumentOpenOverflow = NO;
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return result;
}

// File choice holds just one copied terminal result per window. Sharing the
// owner wait lock lets readiness survive a wake that precedes its next sample.
typedef struct {
    uint64_t retiredGeneration;
    uint64_t generation;
    uint64_t request;
    CjguiInternalFileChoiceStatus status;
    uint32_t length;
    char path[CJGUI_FILE_CHOICE_PATH_CAPACITY];
} CjguiFileChoiceSlot;

static CjguiFileChoiceSlot gCjguiFileChoices[
    sizeof(gCjguiCoordinateSessionGeneration) / sizeof(gCjguiCoordinateSessionGeneration[0])];
static uint64_t gCjguiNextFileChoice = 1;

static void CjguiClearFileChoiceLocked(CjguiFileChoiceSlot *choice) {
    memset(choice->path, 0, choice->length);
    choice->length = 0;
    choice->request = 0;
    choice->status = CJGUI_FILE_CHOICE_NONE;
}

static BOOL CjguiFileChoiceIsPendingLocked(CjguiFileChoiceSlot *choice,
                                           uint64_t generation, uint64_t request) {
    return choice->generation == generation && choice->request == request &&
        choice->status == CJGUI_FILE_CHOICE_PENDING;
}

static void CjguiPublishFileChoice(CJGuiInternalSession *ctx, uint64_t request,
                                  CjguiInternalFileChoiceStatus status, NSData *path) {
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiFileChoiceSlot *choice = &gCjguiFileChoices[ctx.rendererSessionToken - 1];
    BOOL accepted = CjguiFileChoiceIsPendingLocked(choice, ctx.sessionGeneration, request);
    if (accepted) {
        choice->status = status;
        if (status == CJGUI_FILE_CHOICE_SELECTED) {
            choice->length = (uint32_t)path.length;
            memcpy(choice->path, path.bytes, choice->length);
        }
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (accepted) CjguiOwnerPumpTicketNoteWork(ctx);
}

static void CjguiFinishFileChoiceOnMain(uint64_t session, uint64_t generation, uint64_t request,
                                       NSSavePanel *panel, NSModalResponse response) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.sessionGeneration != generation ||
        !panel || ctx.fileChoicePanel != panel) return;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL pending = CjguiFileChoiceIsPendingLocked(&gCjguiFileChoices[session - 1], generation, request);
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (!pending) return;

    ctx.fileChoicePanel = nil;
    [panel orderOut:nil];
    if (response == NSModalResponseCancel) {
        CjguiPublishFileChoice(ctx, request, CJGUI_FILE_CHOICE_CANCELLED, nil);
        return;
    }
    if (response != NSModalResponseOK) {
        CjguiPublishFileChoice(ctx, request, CJGUI_FILE_CHOICE_PANEL_FAILED, nil);
        return;
    }
    NSURL *url;
    if ([panel isKindOfClass:NSOpenPanel.class]) {
        NSArray<NSURL *> *urls = ((NSOpenPanel *)panel).URLs;
        url = urls.count == 1 ? urls.firstObject : nil;
    } else {
        url = panel.URL;
    }
    NSData *bytes = nil;
    CjguiInternalFileChoiceStatus status = url.hasDirectoryPath
        ? CJGUI_FILE_CHOICE_INVALID_SELECTION : CjguiEncodeLocalFileURLPath(url, &bytes);
    CjguiPublishFileChoice(ctx, request, status, bytes);
}

static void CjguiShowFileChoiceOnMain(uint64_t session, uint64_t generation, uint64_t request,
                                     NSString *suggestedSaveName, NSString *initialDirectory) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.sessionGeneration != generation) return;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL pending = CjguiFileChoiceIsPendingLocked(&gCjguiFileChoices[session - 1], generation, request);
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (!pending) return;
    NSWindow *window = ctx.window;
    if (ctx.closeRequested || !window.isVisible) {
        CjguiPublishFileChoice(ctx, request, CJGUI_FILE_CHOICE_WINDOW_NOT_READY, nil);
        return;
    }
    if (window.attachedSheet) {
        CjguiPublishFileChoice(ctx, request, CJGUI_FILE_CHOICE_BUSY, nil);
        return;
    }
    NSSavePanel *panel;
    if (suggestedSaveName) {
        panel = [NSSavePanel savePanel];
        panel.message = @"请选择尚不存在的新文件。";
        if (suggestedSaveName.length) panel.nameFieldStringValue = suggestedSaveName;
        if (initialDirectory.length) panel.directoryURL = [NSURL fileURLWithPath:initialDirectory isDirectory:YES];
    } else {
        NSOpenPanel *open = [NSOpenPanel openPanel];
        open.canChooseFiles = YES;
        open.canChooseDirectories = NO;
        open.canCreateDirectories = NO;
        open.allowsMultipleSelection = NO;
        panel = open;
    }
    if (!panel) {
        CjguiPublishFileChoice(ctx, request, CJGUI_FILE_CHOICE_PANEL_FAILED, nil);
        return;
    }
    ctx.fileChoicePanel = panel;
    __weak NSSavePanel *weakPanel = panel;
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        CjguiFinishFileChoiceOnMain(session, generation, request, weakPanel, response);
    }];
}

static CjguiInternalFileChoiceStatus CjguiBeginFileChoice(uint64_t session,
    NSString *suggestedSaveName, NSString *initialDirectory, uint64_t *out_request) {
    if (!out_request) return CJGUI_FILE_CHOICE_PANEL_FAILED;
    *out_request = 0;
    if (!session || session > kCjguiSessionCapacity ||
        (!CjguiIsMainThread() && !gCjguiMainThreadDispatchEnabled)) {
        return CJGUI_FILE_CHOICE_WINDOW_NOT_READY;
    }
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    uint64_t generation = CjguiOwnerPumpLiveSessionGeneration(session);
    CjguiFileChoiceSlot *choice = &gCjguiFileChoices[session - 1];
    if (!generation || choice->retiredGeneration == generation) {
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        return CJGUI_FILE_CHOICE_WINDOW_NOT_READY;
    }
    if (choice->request) {
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        return CJGUI_FILE_CHOICE_BUSY;
    }
    if (gCjguiNextFileChoice == UINT64_MAX) {
        pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
        return CJGUI_FILE_CHOICE_PANEL_FAILED;
    }
    uint64_t request = gCjguiNextFileChoice++;
    choice->generation = generation;
    choice->request = request;
    choice->status = CJGUI_FILE_CHOICE_PENDING;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    *out_request = request;
    dispatch_async(dispatch_get_main_queue(), ^{
        CjguiShowFileChoiceOnMain(session, generation, request, suggestedSaveName, initialDirectory);
    });
    return CJGUI_FILE_CHOICE_PENDING;
}

CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_file_choice(uint64_t session, uint64_t *out_request) {
    return CjguiBeginFileChoice(session, nil, nil, out_request);
}

CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_save_file_choice(uint64_t session, const char *suggested_name,
                                               uint32_t length, uint64_t *out_request) {
    return cjgui_internal_renderer_begin_save_file_choice_at(session, suggested_name, length, NULL, 0, out_request);
}

CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_save_file_choice_at(uint64_t session, const char *suggested_name,
    uint32_t length, const char *directory, uint32_t directory_length, uint64_t *out_request) {
    if (!out_request) return CJGUI_FILE_CHOICE_PANEL_FAILED;
    *out_request = 0;
    if (length > 255 || (length && (!suggested_name || memchr(suggested_name, '\0', length)))) {
        return CJGUI_FILE_CHOICE_INVALID_SUGGESTED_NAME;
    }
    // Own the name before crossing to the AppKit queue; the FFI caller
    // releases its UTF-8 buffer at the end of this call.
    NSString *suggestion = length ? [[NSString alloc] initWithBytes:suggested_name
        length:length encoding:NSUTF8StringEncoding] : @"";
    if (!suggestion || [suggestion containsString:@"/"] ||
        [suggestion isEqualToString:@"."] || [suggestion isEqualToString:@".."]) {
        return CJGUI_FILE_CHOICE_INVALID_SUGGESTED_NAME;
    }
    NSString *initialDirectory = nil;
    if (directory_length) {
        if (directory_length >= 4096 || !directory || memchr(directory, '\0', directory_length)) {
            return CJGUI_FILE_CHOICE_INVALID_INITIAL_DIRECTORY;
        }
        initialDirectory = [[NSString alloc] initWithBytes:directory length:directory_length encoding:NSUTF8StringEncoding];
        if (!initialDirectory.isAbsolutePath) return CJGUI_FILE_CHOICE_INVALID_INITIAL_DIRECTORY;
    }
    return CjguiBeginFileChoice(session, suggestion, initialDirectory, out_request);
}

CjguiInternalFileChoiceStatus
cjgui_internal_renderer_take_file_choice(uint64_t session, uint64_t request,
                                         char *out_path, uint32_t capacity, uint32_t *out_length) {
    if (!out_length) return CJGUI_FILE_CHOICE_PANEL_FAILED;
    *out_length = 0;
    if (!session || session > kCjguiSessionCapacity || !request) return CJGUI_FILE_CHOICE_NONE;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiFileChoiceSlot *choice = &gCjguiFileChoices[session - 1];
    CjguiInternalFileChoiceStatus status = CJGUI_FILE_CHOICE_NONE;
    if (choice->request == request && choice->generation == CjguiOwnerPumpLiveSessionGeneration(session)) {
        status = choice->status;
        if (status == CJGUI_FILE_CHOICE_SELECTED) {
            if (!out_path || capacity < choice->length) {
                status = CJGUI_FILE_CHOICE_PATH_TOO_LONG;
            } else {
                memcpy(out_path, choice->path, choice->length);
                *out_length = choice->length;
            }
        }
        if (status != CJGUI_FILE_CHOICE_PENDING) CjguiClearFileChoiceLocked(choice);
    }
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    return status;
}

static void CjguiRetireFileChoice(CJGuiInternalSession *ctx) {
    uint64_t session = ctx.rendererSessionToken;
    if (!session || session > kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    CjguiFileChoiceSlot *choice = &gCjguiFileChoices[session - 1];
    choice->retiredGeneration = ctx.sessionGeneration;
    if (choice->generation == ctx.sessionGeneration) CjguiClearFileChoiceLocked(choice);
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);

    // Invalidate first: cancel may call the handler before returning, and a
    // deferred handler must also refuse a reused session slot.
    NSSavePanel *panel = ctx.fileChoicePanel;
    ctx.fileChoicePanel = nil;
    [panel cancel:nil];
}
