// Narrow real AppKit test for the two modes sharing one window slot.
#import <AppKit/AppKit.h>
#import "../cjgui_internal_renderer.h"

static uint64_t session;
static int failed;
static void check(BOOL value, const char *name) {
    printf("SAVE_PANEL %s %s\n", value ? "PASS" : "FAIL", name);
    fflush(stdout);
    if (!value) failed = 1;
}
static CjguiInternalFileChoiceStatus take(uint64_t request) {
    char bytes[CJGUI_FILE_CHOICE_PATH_CAPACITY];
    uint32_t length;
    return cjgui_internal_renderer_take_file_choice(session, request, bytes, sizeof(bytes), &length);
}
static void after(dispatch_block_t action) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC),
                   dispatch_get_main_queue(), action);
}
static void stop(void) {
    if (session) {
        check(cjgui_internal_renderer_destroy(session) == CJGUI_INTERNAL_RENDERER_OK, "destroy");
        session = 0;
    }
    cjgui_internal_renderer_request_application_stop();
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CjguiInternalRendererConfig config = {.windowWidth=460, .windowHeight=300};
        CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        session = cjgui_internal_renderer_create(&config,&status);
        if (!session || status != CJGUI_INTERNAL_RENDERER_OK) return 2;
        const char *title = "CJGUI r66 save panel fixture";
        if (cjgui_internal_renderer_set_window_title(session, title) != CJGUI_INTERNAL_RENDERER_OK) {
            stop();
            return 2;
        }
        NSWindow *parent = nil;
        for (NSWindow *window in NSApp.windows) {
            if ([window.title isEqualToString:@"CJGUI r66 save panel fixture"]) parent = window;
        }
        if (!parent) { stop(); return 2; }
        dispatch_async(dispatch_get_main_queue(), ^{
            uint64_t save = 0, other = 54;
            const char invalid[] = "folder/name";
            check(cjgui_internal_renderer_begin_save_file_choice(session, invalid, sizeof(invalid)-1, &other)
                  == CJGUI_FILE_CHOICE_INVALID_SUGGESTED_NAME && other == 0, "strict_basename");
            char suggestion[] = "原建议 名.txt";
            check(cjgui_internal_renderer_begin_save_file_choice(session,suggestion,sizeof(suggestion)-1,&save)
                  == CJGUI_FILE_CHOICE_PENDING && save != 0, "save_pending");
            memset(suggestion, 'x', sizeof(suggestion)-1);
            check(cjgui_internal_renderer_begin_file_choice(session,&other)
                  == CJGUI_FILE_CHOICE_BUSY && !other, "open_while_save_is_busy");
            after(^{
                NSSavePanel *sheet = (NSSavePanel *)parent.attachedSheet;
                if (![sheet isKindOfClass:NSSavePanel.class] || [sheet isKindOfClass:NSOpenPanel.class]) {
                    check(NO, "actual_save_sheet");
                    stop();
                    return;
                }
                check(sheet.sheetParent == parent && [sheet.nameFieldStringValue isEqualToString:@"原建议 名.txt"],
                      "actual_parent_save_sheet_with_copied_name");
                [sheet cancel:nil];
                after(^{
                    check(take(save) == CJGUI_FILE_CHOICE_CANCELLED && take(save) == CJGUI_FILE_CHOICE_NONE,
                          "save_cancel_consumed_once");
                    uint64_t open = 0, refused = 92;
                    check(cjgui_internal_renderer_begin_file_choice(session,&open) == CJGUI_FILE_CHOICE_PENDING,
                          "open_admitted_after_save");
                    check(cjgui_internal_renderer_begin_save_file_choice(session,NULL,0,&refused)
                          == CJGUI_FILE_CHOICE_BUSY && !refused, "save_while_open_is_busy");
                    after(^{
                        NSOpenPanel *openSheet = (NSOpenPanel *)parent.attachedSheet;
                        check([openSheet isKindOfClass:NSOpenPanel.class] && openSheet.sheetParent == parent,
                              "actual_parent_open_sheet");
                        [openSheet cancel:nil];
                        after(^{
                            check(take(open) == CJGUI_FILE_CHOICE_CANCELLED && take(open) == CJGUI_FILE_CHOICE_NONE,
                                  "open_cancel_consumed_once");
                            stop();
                        });
                    });
                });
            });
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            check(NO, "deadline");
            stop();
        });
        [NSApp run];
        return failed;
    }
}
