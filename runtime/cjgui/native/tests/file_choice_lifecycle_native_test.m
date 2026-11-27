// AppKit lifecycle probe linked against the ordinary consumer's renderer.
// Only this probe holds an actual AppKit cancellation until after slot reuse.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

#import "../cjgui_internal_renderer.h"

extern int32_t cjgui_internal_renderer_owner_wait_idle_work(uint64_t revision, uint64_t deadline, uint64_t *idle);
extern uint64_t cjgui_internal_renderer_owner_clock_ns(void);

typedef void (^SheetCompletion)(NSModalResponse);
typedef void (*BeginSheet)(id, SEL, NSWindow *, SheetCompletion);
static BeginSheet originalBeginSheet;
static void (^sheetShown)(NSWindow *, NSOpenPanel *);
static SheetCompletion receiptObserved;
static dispatch_block_t heldCancellation;
static NSOpenPanel *retiredPanel;
static BOOL holdNextCancellation;
static uint64_t session;
static int failed;

static void check(BOOL pass, const char *name) {
    printf("FILE_CHOICE %s %s\n", pass ? "PASS" : "FAIL", name);
    fflush(stdout);
    if (!pass) failed = 1;
}

static void observeSheet(id panel, SEL selector, NSWindow *window, SheetCompletion completion) {
    __weak NSOpenPanel *weakPanel = panel;
    originalBeginSheet(panel, selector, window, ^(NSModalResponse response) {
        if (holdNextCancellation) {
            holdNextCancellation = NO;
            retiredPanel = weakPanel;
            heldCancellation = ^{ completion(response); };
        } else {
            completion(response);
        }
        SheetCompletion observed = receiptObserved;
        dispatch_async(dispatch_get_main_queue(), ^{ if (observed) observed(response); });
    });
    __weak NSWindow *weakWindow = window;
    void (^shown)(NSWindow *, NSOpenPanel *) = sheetShown;
    dispatch_async(dispatch_get_main_queue(), ^{ if (shown) shown(weakWindow, weakPanel); });
}

static uint64_t openWindow(const char *title) {
    CjguiInternalRendererConfig config = { .windowWidth = 560, .windowHeight = 320 };
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t token = cjgui_internal_renderer_create(&config, &status);
    check(token && status == CJGUI_INTERNAL_RENDERER_OK, "real_renderer_window");
    if (token) {
        check(cjgui_internal_renderer_set_window_title(token, title) == CJGUI_INTERNAL_RENDERER_OK,
              "window_title");
    }
    return token;
}

static CjguiInternalFileChoiceStatus take(uint64_t token, uint64_t request) {
    char path[CJGUI_FILE_CHOICE_PATH_CAPACITY];
    uint32_t length;
    return cjgui_internal_renderer_take_file_choice(token, request, path, sizeof(path), &length);
}

static void finish(void) {
    if (session) {
        check(cjgui_internal_renderer_destroy(session) == CJGUI_INTERNAL_RENDERER_OK, "final_destroy");
        session = 0;
    }
    sheetShown = nil;
    receiptObserved = nil;
    heldCancellation = nil;
    retiredPanel = nil;
    cjgui_internal_renderer_request_application_stop();
}

static void closeAndReplay(uint64_t oldSession, uint64_t generation) {
    __block uint64_t retiringRequest = 0;
    sheetShown = ^(NSWindow *window, NSOpenPanel *panel) {
        check(window && panel && window.attachedSheet == panel, "retiring_sheet_attached");
        holdNextCancellation = YES;
        receiptObserved = ^(NSModalResponse response) {
            check(response == NSModalResponseCancel && heldCancellation && retiredPanel,
                  "real_appkit_cancellation_intercepted");
            check(take(oldSession, retiringRequest) == CJGUI_FILE_CHOICE_NONE, "retired_request_absent");
            check(!window.attachedSheet, "retired_parent_has_no_sheet");
            session = openWindow("CJGUI r65 file choice replacement");
            uint64_t liveGeneration = cjgui_internal_renderer_trace_session_generation(session);
            check(session == oldSession && generation != liveGeneration && liveGeneration,
                  "same_slot_new_generation");
            __block uint64_t next = 0;
            sheetShown = ^(NSWindow *newWindow, NSOpenPanel *newPanel) {
                check(newWindow != window && newPanel && newWindow.attachedSheet == newPanel,
                      "replacement_owns_its_sheet");
                dispatch_block_t deliver = heldCancellation;
                heldCancellation = nil;
                if (deliver) deliver();
                retiredPanel = nil;
                check(take(session, retiringRequest) == CJGUI_FILE_CHOICE_NONE, "late_callback_left_no_result");
                check(take(session, next) == CJGUI_FILE_CHOICE_PENDING, "late_callback_kept_new_pending");
                receiptObserved = ^(NSModalResponse finalResponse) {
                    check(finalResponse == NSModalResponseCancel &&
                          take(session, next) == CJGUI_FILE_CHOICE_CANCELLED &&
                          take(session, next) == CJGUI_FILE_CHOICE_NONE, "replacement_cancels_and_consumes_once");
                    finish();
                };
                [newPanel cancel:nil];
            };
            check(cjgui_internal_renderer_begin_file_choice(session, &next) == CJGUI_FILE_CHOICE_PENDING,
                  "replacement_admission");
        };
        check(cjgui_internal_renderer_destroy(oldSession) == CJGUI_INTERNAL_RENDERER_OK,
              "committed_destroy_while_sheet_open");
        session = 0;
    };
    check(cjgui_internal_renderer_begin_file_choice(session, &retiringRequest) == CJGUI_FILE_CHOICE_PENDING,
          "second_admission");
}

static void initialChoice(void) {
    uint64_t none = 123;
    check(cjgui_internal_renderer_begin_file_choice(0, &none) == CJGUI_FILE_CHOICE_WINDOW_NOT_READY && !none,
          "unready_window");
    uint64_t token = session;
    uint64_t generation = cjgui_internal_renderer_trace_session_generation(token);
    __block uint64_t request = 0;
    sheetShown = ^(NSWindow *window, NSOpenPanel *panel) {
        check(panel && window.attachedSheet == panel && panel.sheetParent == window, "real_parent_sheet");
        receiptObserved = ^(NSModalResponse response) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                // Sample the revision AFTER completion. An edge-only wake
                // would wait until this actual scheduler deadline expires.
                uint64_t revision = cjgui_internal_renderer_owner_work_revision();
                uint64_t start = cjgui_internal_renderer_owner_clock_ns(), idle = 0;
                int32_t status = cjgui_internal_renderer_owner_wait_idle_work(revision, start + 800000000, &idle);
                CjguiInternalFileChoiceStatus first = take(token, request);
                CjguiInternalFileChoiceStatus second = take(token, request);
                dispatch_async(dispatch_get_main_queue(), ^{
                    check(status == CJGUI_INTERNAL_RENDERER_OK && idle == 0, "terminal_readiness_survives_revision_sample");
                    check(response == NSModalResponseCancel && first == CJGUI_FILE_CHOICE_CANCELLED &&
                          second == CJGUI_FILE_CHOICE_NONE, "system_cancel_consumed_once");
                    closeAndReplay(token, generation);
                });
            });
        };
        // Let the opening notifications settle, then deliver an explicit
        // existing scheduler wake to the uncapped wait. The owner also
        // executes a real renderer command while the sheet remains attached.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            uint64_t revision = cjgui_internal_renderer_owner_work_revision();
            __block uint64_t notifiedRevision = 0;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                uint64_t start = cjgui_internal_renderer_owner_clock_ns(), idle = 0;
                int32_t status = cjgui_internal_renderer_owner_wait_idle_work(revision, start + 1500000000, &idle);
                uint64_t elapsed = cjgui_internal_renderer_owner_clock_ns() - start;
                uint64_t wokeAt = cjgui_internal_renderer_owner_work_revision();
                CjguiInternalRendererStatus title = cjgui_internal_renderer_set_window_title(
                    token, "CJGUI r65 owner remained responsive");
                CjguiInternalFileChoiceStatus pending = take(token, request);
                dispatch_async(dispatch_get_main_queue(), ^{
                    check(status == CJGUI_INTERNAL_RENDERER_OK && idle > 0 && elapsed < 1000000000 &&
                          notifiedRevision > revision && wokeAt >= notifiedRevision &&
                          title == CJGUI_INTERNAL_RENDERER_OK &&
                          pending == CJGUI_FILE_CHOICE_PENDING && window.attachedSheet == panel,
                          "owner_services_existing_wake_during_sheet");
                    printf("FILE_CHOICE owner_wait_ns=%llu condition_idle_ns=%llu work_revision=%llu notified=%llu\n",
                           (unsigned long long)elapsed, (unsigned long long)idle,
                           (unsigned long long)wokeAt, (unsigned long long)notifiedRevision);
                    [panel cancel:nil];
                });
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                cjgui_internal_renderer_owner_notify_work();
                notifiedRevision = cjgui_internal_renderer_owner_work_revision();
            });
        });
    };
    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
    __block CjguiInternalFileChoiceStatus admission, duplicate;
    __block uint64_t refused = 123;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        admission = cjgui_internal_renderer_begin_file_choice(token, &request);
        duplicate = cjgui_internal_renderer_begin_file_choice(token, &refused);
        dispatch_semaphore_signal(answered);
    });
    BOOL returned = dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
    check(returned && admission == CJGUI_FILE_CHOICE_PENDING && request, "owner_returns_before_main_queue");
    check(returned && duplicate == CJGUI_FILE_CHOICE_BUSY && !refused, "same_window_busy");
    if (!returned) finish();
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        session = openWindow("CJGUI r65 file choice probe");
        if (!session) return 1;
        cjgui_internal_renderer_enable_main_thread_dispatch();
        Method method = class_getInstanceMethod(NSOpenPanel.class, @selector(beginSheetModalForWindow:completionHandler:));
        originalBeginSheet = (BeginSheet)method_setImplementation(method, (IMP)observeSheet);
        dispatch_async(dispatch_get_main_queue(), ^{ initialChoice(); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            check(NO, "bounded_probe_deadline");
            finish();
        });
        [NSApp run];
        method_setImplementation(method, (IMP)originalBeginSheet);
        return failed;
    }
}
