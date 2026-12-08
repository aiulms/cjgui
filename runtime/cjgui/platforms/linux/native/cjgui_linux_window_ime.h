#ifndef CJGUI_LINUX_WINDOW_IME_H
#define CJGUI_LINUX_WINDOW_IME_H
#include "cjgui_linux_window.h"
#include <X11/Xlib.h>

/* Per-window input-method state. Xlib callback records stay at a stable address. */
typedef struct CjguiLinuxIme {
    // XIM/XIC。预编辑缓冲区只保存纯文本；caret 是 preedit 内部的字符位置。
    XIM xim;
    XIC xic;
    Window ime_root;
    Atom ime_servers;
    int ime_attach_pending;
    int ime_closing;
    int ime_focused;
    char ime_preedit[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    size_t ime_preedit_length;
    int ime_preedit_active;
    int ime_preedit_caret;
    char ime_last_preedit[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    size_t ime_last_preedit_length;
    int ime_last_active;
    int ime_last_caret;
    double ime_spot_x;
    double ime_spot_y;
    double ime_spot_height;
    int ime_spot_valid;
    // Xlib 不复制回调记录；它们必须活得和 IC 一样久。
    XIMCallback ime_start_cb;
    XIMCallback ime_done_cb;
    XIMCallback ime_draw_cb;
    XIMCallback ime_caret_cb;
    XIMCallback ime_im_destroy_cb;
    XIMCallback ime_ic_destroy_cb;

} CjguiLinuxIme;
#if defined(__GNUC__)
#define CJGUI_IME_PRIVATE __attribute__((visibility("hidden")))
#else
#define CJGUI_IME_PRIVATE
#endif
CJGUI_IME_PRIVATE CjguiLinuxIme *cjgui_linux_window_ime_state(CjguiLinuxWindow *window);
CJGUI_IME_PRIVATE Display *cjgui_linux_window_ime_display(CjguiLinuxWindow *window);
CJGUI_IME_PRIVATE Window cjgui_linux_window_ime_xid(CjguiLinuxWindow *window);
CJGUI_IME_PRIVATE double cjgui_linux_window_ime_scale(CjguiLinuxWindow *window);
CJGUI_IME_PRIVATE int cjgui_linux_window_ime_destroyed(CjguiLinuxWindow *window);
CJGUI_IME_PRIVATE void cjgui_linux_window_ime_event_init(CjguiLinuxWindowEvent *, uint32_t, uint64_t);
CJGUI_IME_PRIVATE int cjgui_linux_window_ime_deliver(CjguiLinuxWindow *, const CjguiLinuxWindowEvent *, CjguiLinuxWindowEvent *, uint32_t, uint32_t *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_clear_preedit(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_fill_event(CjguiLinuxWindow *, uint32_t, uint64_t, const char *, size_t, CjguiLinuxWindowEvent *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_replay_spot(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_flush(CjguiLinuxWindow *, uint64_t, CjguiLinuxWindowEvent *, uint32_t, uint32_t *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_focus(CjguiLinuxWindow *, int);
CJGUI_IME_PRIVATE void cjgui_linux_ime_drop_context(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_close(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_watch_servers(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_reconcile(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_set_spot(CjguiLinuxWindow *, double, double, double);
CJGUI_IME_PRIVATE int cjgui_linux_ime_debug_enabled(void);
CJGUI_IME_PRIVATE XIC cjgui_linux_ime_context(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE int cjgui_linux_ime_attach_pending(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE int cjgui_linux_ime_has_preedit(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE int cjgui_linux_ime_is_composing(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE int cjgui_linux_ime_spot_needs_replay(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_clear_published(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_request_attach(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_begin_close(CjguiLinuxWindow *);
CJGUI_IME_PRIVATE void cjgui_linux_ime_observe_event(CjguiLinuxWindow *, const XEvent *);
#undef CJGUI_IME_PRIVATE
#endif
