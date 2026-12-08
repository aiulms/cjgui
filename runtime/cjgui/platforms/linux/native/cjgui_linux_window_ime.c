#include "cjgui_linux_window_ime.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

// 正式验收默认安静；排查输入法链路时用 CJGUI_IME_DEBUG=1 打开逐键诊断。
int cjgui_linux_ime_debug_enabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        const char *value = getenv("CJGUI_IME_DEBUG");
        enabled = (value != NULL && value[0] != '\0' && strcmp(value, "0") != 0) ? 1 : 0;
    }
    return enabled;
}

#define CJGUI_IME_LOG(...)                                                        \
    do {                                                                          \
        if (cjgui_linux_ime_debug_enabled()) {                                    \
            fprintf(stderr, "[cjgui-linux-ime] " __VA_ARGS__);                    \
            fflush(stderr);                                                       \
        }                                                                         \
    } while (0)

// 预编辑字符索引 -> UTF-8 字节偏移（不切开多字节字符）。
static size_t cjgui_linux_ime_char_offset(const char *text, size_t length, int chars) {
    size_t offset = 0u;
    int seen = 0;
    while (offset < length && seen < chars) {
        unsigned char c = (unsigned char)text[offset];
        size_t step = 1u;
        if ((c & 0xE0u) == 0xC0u) step = 2u;
        else if ((c & 0xF0u) == 0xE0u) step = 3u;
        else if ((c & 0xF8u) == 0xF0u) step = 4u;
        if (offset + step > length) step = 1u;
        offset += step;
        seen += 1;
    }
    return offset;
}

static uint32_t cjgui_linux_utf16_for_prefix(const char *text, size_t length, size_t byte_offset) {
    if (byte_offset > length) byte_offset = length;
    uint32_t units = 0u;
    size_t index = 0u;
    while (index < byte_offset) {
        unsigned char c = (unsigned char)text[index];
        size_t step = 1u;
        uint32_t scalar = c;
        if ((c & 0xE0u) == 0xC0u) { step = 2u; scalar = c & 0x1Fu; }
        else if ((c & 0xF0u) == 0xE0u) { step = 3u; scalar = c & 0x0Fu; }
        else if ((c & 0xF8u) == 0xF0u) { step = 4u; scalar = c & 0x07u; }
        if (index + step > length) step = 1u;
        for (size_t i = 1u; i < step; i++) {
            scalar = (scalar << 6) | ((uint32_t)text[index + i] & 0x3Fu);
        }
        units += (scalar > 0xFFFFu) ? 2u : 1u;
        index += step;
    }
    return units;
}

void cjgui_linux_ime_clear_preedit(CjguiLinuxWindow *window) {
    cjgui_linux_window_ime_state(window)->ime_preedit_length = 0u;
    cjgui_linux_window_ime_state(window)->ime_preedit[0] = '\0';
    cjgui_linux_window_ime_state(window)->ime_preedit_active = 0;
    cjgui_linux_window_ime_state(window)->ime_preedit_caret = 0;
}

// 应用一次增量 preedit 更新。容量不足时整条拒绝（保留上一份 preedit），
// 绝不截断成半个字符；提交路径不依赖这份缓存，所以不会因此丢已提交文本。
static void cjgui_linux_ime_apply_draw(CjguiLinuxWindow *window, XIMPreeditDrawCallbackStruct *draw) {
    int first = draw->chg_first;
    int remove = draw->chg_length;
    if (first < 0) first = 0;
    if (remove < 0) remove = 0;
    const char *old = cjgui_linux_window_ime_state(window)->ime_preedit;
    size_t old_length = cjgui_linux_window_ime_state(window)->ime_preedit_length;
    size_t before = cjgui_linux_ime_char_offset(old, old_length, first);
    size_t after = cjgui_linux_ime_char_offset(old, old_length, first + remove);

    char inserted[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    size_t insert_length = 0u;
    if (draw->text != NULL) {
        if (draw->text->encoding_is_wchar) {
            const wchar_t *wtext = draw->text->string.wide_char;
            if (wtext != NULL) {
                size_t space = sizeof(inserted) - 1u;
                size_t converted = wcstombs(inserted, wtext, space);
                if (converted == (size_t)-1) return;
                insert_length = converted;
            }
        } else {
            const char *mtext = draw->text->string.multi_byte;
            if (mtext != NULL) {
                // XIMText.length 计的是字符数；多字节串按 NUL 结尾的字节数
                // 合并，否则中文会被截成半个 UTF-8 字符。
                insert_length = strlen(mtext);
                if (insert_length >= sizeof(inserted)) return;
                memcpy(inserted, mtext, insert_length);
            }
        }
    }
    inserted[insert_length] = '\0';

    size_t new_length = before + insert_length + (old_length - after);
    if (new_length >= sizeof(cjgui_linux_window_ime_state(window)->ime_preedit)) {
        fprintf(stderr, "[cjgui-linux-window] preedit rejected: %zu bytes exceed capacity\n",
                new_length);
        fflush(stderr);
        return;
    }
    char merged[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    memcpy(merged, old, before);
    if (insert_length > 0u) memcpy(merged + before, inserted, insert_length);
    memcpy(merged + before + insert_length, old + after, old_length - after);
    merged[new_length] = '\0';
    memcpy(cjgui_linux_window_ime_state(window)->ime_preedit, merged, new_length + 1u);
    cjgui_linux_window_ime_state(window)->ime_preedit_length = new_length;
    cjgui_linux_window_ime_state(window)->ime_preedit_active = 1;
    if (cjgui_linux_window_ime_state(window)->ime_preedit_caret > (int)new_length) cjgui_linux_window_ime_state(window)->ime_preedit_caret = (int)new_length;
}

static void cjgui_linux_ime_preedit_start_cb(XIC ic, XPointer client, XPointer call) {
    (void)call;
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (window == NULL || cjgui_linux_window_ime_state(window)->xic != ic) return;
    cjgui_linux_window_ime_state(window)->ime_preedit_active = 1;
    cjgui_linux_window_ime_state(window)->ime_preedit_caret = 0;
    CJGUI_IME_LOG("preedit start\n");
}

static void cjgui_linux_ime_preedit_done_cb(XIC ic, XPointer client, XPointer call) {
    (void)call;
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (window == NULL || cjgui_linux_window_ime_state(window)->xic != ic) return;
    cjgui_linux_window_ime_state(window)->ime_preedit_active = 0;
    CJGUI_IME_LOG("preedit done (len=%zu)\n", cjgui_linux_window_ime_state(window)->ime_preedit_length);
}

static void cjgui_linux_ime_preedit_draw_cb(XIC ic, XPointer client, XIMPreeditDrawCallbackStruct *draw) {
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (window == NULL || cjgui_linux_window_ime_state(window)->xic != ic || draw == NULL) return;
    CJGUI_IME_LOG("preedit draw first=%d remove=%d text=%s\n", draw->chg_first, draw->chg_length,
                  (draw->text != NULL && !draw->text->encoding_is_wchar &&
                   draw->text->string.multi_byte != NULL)
                      ? draw->text->string.multi_byte
                      : "<wchar/none>");
    cjgui_linux_ime_apply_draw(window, draw);
    // IBus delivers the caret in the same draw callback. SDL's X11 backend
    // consumes it here too; relying only on the separate caret callback leaves
    // the caret at 0 for engines that never send one.
    if (draw->caret >= 0) {
        cjgui_linux_window_ime_state(window)->ime_preedit_caret = (int)draw->caret;
        if (cjgui_linux_window_ime_state(window)->ime_preedit_caret > (int)cjgui_linux_window_ime_state(window)->ime_preedit_length) {
            cjgui_linux_window_ime_state(window)->ime_preedit_caret = (int)cjgui_linux_window_ime_state(window)->ime_preedit_length;
        }
        CJGUI_IME_LOG("preedit draw caret pos=%d\n", cjgui_linux_window_ime_state(window)->ime_preedit_caret);
    }
}

static void cjgui_linux_ime_preedit_caret_cb(XIC ic, XPointer client, XIMPreeditCaretCallbackStruct *caret) {
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (window == NULL || cjgui_linux_window_ime_state(window)->xic != ic || caret == NULL) return;
    if (caret->position >= 0) cjgui_linux_window_ime_state(window)->ime_preedit_caret = (int)caret->position;
    CJGUI_IME_LOG("preedit caret pos=%d\n", caret->position);
}

void cjgui_linux_ime_fill_event(CjguiLinuxWindow *window, uint32_t kind, uint64_t time_ms,
                                       const char *text, size_t length, CjguiLinuxWindowEvent *event) {
    cjgui_linux_window_ime_event_init(event, kind, time_ms);
    if (text == NULL) length = 0u;
    if (length >= sizeof(event->utf8)) length = sizeof(event->utf8) - 1u;
    if (length > 0u) memcpy(event->utf8, text, length);
    event->utf8[length] = '\0';
    event->utf8Length = (uint32_t)length;
    if (kind == CJGUI_LINUX_WINDOW_EVENT_COMPOSITION_UPDATE) {
        size_t caret_bytes = cjgui_linux_ime_char_offset(text, length, cjgui_linux_window_ime_state(window)->ime_preedit_caret);
        event->compositionCaret16 = cjgui_linux_utf16_for_prefix(text, length, caret_bytes);
    }
}

void cjgui_linux_ime_replay_spot(CjguiLinuxWindow *window) {
    if (!cjgui_linux_window_ime_state(window)->ime_spot_valid) return;
    cjgui_linux_window_ime_state(window)->ime_spot_valid = 0;
    cjgui_linux_window_set_ime_spot(window, cjgui_linux_window_ime_state(window)->ime_spot_x, cjgui_linux_window_ime_state(window)->ime_spot_y,
                                   cjgui_linux_window_ime_state(window)->ime_spot_height);
}

// 把输入法回调积累的状态变化变成上层的 update/cancel。提交文本走单独事件，
// 不在这里推 cancel；没有变化不重复上报。
void cjgui_linux_ime_flush(CjguiLinuxWindow *window, uint64_t time_ms,
                                  CjguiLinuxWindowEvent *out_events, uint32_t limit,
                                  uint32_t *out_count) {
    // The candidate panel can attach after the XIM context took focus.
    // Publish the spot when the first mark arrives, even at a clipped caret
    // whose local coordinates did not change. This runs outside XIM callbacks.
    if (cjgui_linux_window_ime_state(window)->ime_focused && cjgui_linux_window_ime_state(window)->ime_preedit_active &&
        cjgui_linux_window_ime_state(window)->ime_preedit_length > 0u && !cjgui_linux_window_ime_state(window)->ime_last_active) {
        cjgui_linux_ime_replay_spot(window);
    }
    int active = cjgui_linux_window_ime_state(window)->ime_preedit_active && cjgui_linux_window_ime_state(window)->ime_preedit_length > 0u;
    size_t length = cjgui_linux_window_ime_state(window)->ime_preedit_length;
    int caret = cjgui_linux_window_ime_state(window)->ime_preedit_caret;
    if (active) {
        if (cjgui_linux_window_ime_state(window)->ime_last_active && cjgui_linux_window_ime_state(window)->ime_last_preedit_length == length &&
            cjgui_linux_window_ime_state(window)->ime_last_caret == caret &&
            memcmp(cjgui_linux_window_ime_state(window)->ime_last_preedit, cjgui_linux_window_ime_state(window)->ime_preedit, length) == 0) {
            return;
        }
        CjguiLinuxWindowEvent event;
        cjgui_linux_ime_fill_event(window, CJGUI_LINUX_WINDOW_EVENT_COMPOSITION_UPDATE, time_ms,
                                   cjgui_linux_window_ime_state(window)->ime_preedit, length, &event);
        cjgui_linux_window_ime_deliver(window, &event, out_events, limit, out_count);
    } else if (cjgui_linux_window_ime_state(window)->ime_last_active) {
        CjguiLinuxWindowEvent event;
        cjgui_linux_ime_fill_event(window, CJGUI_LINUX_WINDOW_EVENT_COMPOSITION_CANCEL, time_ms,
                                   NULL, 0u, &event);
        cjgui_linux_window_ime_deliver(window, &event, out_events, limit, out_count);
    }
    cjgui_linux_window_ime_state(window)->ime_last_active = active;
    cjgui_linux_window_ime_state(window)->ime_last_caret = caret;
    cjgui_linux_window_ime_state(window)->ime_last_preedit_length = length;
    if (length > 0u) memcpy(cjgui_linux_window_ime_state(window)->ime_last_preedit, cjgui_linux_window_ime_state(window)->ime_preedit, length);
    cjgui_linux_window_ime_state(window)->ime_last_preedit[length] = '\0';
}

void cjgui_linux_ime_focus(CjguiLinuxWindow *window, int focused) {
    if (cjgui_linux_window_ime_state(window)->xic == NULL || cjgui_linux_window_ime_state(window)->ime_focused == focused) return;
    cjgui_linux_window_ime_state(window)->ime_focused = focused;
    if (focused) {
        XSetICFocus(cjgui_linux_window_ime_state(window)->xic);
        cjgui_linux_ime_replay_spot(window);
        CJGUI_IME_LOG("focus in -> XSetICFocus window=0x%lx\n", cjgui_linux_window_ime_xid(window));
    } else {
        XUnsetICFocus(cjgui_linux_window_ime_state(window)->xic);
        CJGUI_IME_LOG("focus out -> XUnsetICFocus window=0x%lx\n", cjgui_linux_window_ime_xid(window));
    }
}

void cjgui_linux_ime_drop_context(CjguiLinuxWindow *window) {
    cjgui_linux_ime_focus(window, 0);
    if (cjgui_linux_window_ime_state(window)->xic != NULL) {
        XIC ic = cjgui_linux_window_ime_state(window)->xic;
        cjgui_linux_window_ime_state(window)->xic = NULL;
        XDestroyIC(ic);
    }
}

void cjgui_linux_ime_close(CjguiLinuxWindow *window) {
    cjgui_linux_ime_drop_context(window);
    if (cjgui_linux_window_ime_state(window)->xim != NULL) {
        XIM im = cjgui_linux_window_ime_state(window)->xim;
        cjgui_linux_window_ime_state(window)->xim = NULL;
        XCloseIM(im);
    }
}

// Xlib is retiring these objects. Record the loss without trying to close or
// recreate them inside its callback. The owner event pump then cancels the
// published preedit and handles requests to attach to the replacement.
static void cjgui_linux_ime_im_destroyed(XIM im, XPointer client, XPointer call) {
    (void)call;
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (cjgui_linux_window_ime_state(window)->xim != im) return;
    cjgui_linux_window_ime_state(window)->xim = NULL;
    cjgui_linux_window_ime_state(window)->xic = NULL;
    cjgui_linux_window_ime_state(window)->ime_focused = 0;
    cjgui_linux_ime_clear_preedit(window);
    cjgui_linux_window_ime_state(window)->ime_attach_pending = 1;
    CJGUI_IME_LOG("IM destroyed window=0x%lx\n", cjgui_linux_window_ime_xid(window));
}

static void cjgui_linux_ime_ic_destroyed(XIC ic, XPointer client, XPointer call) {
    (void)call;
    CjguiLinuxWindow *window = (CjguiLinuxWindow *)client;
    if (cjgui_linux_window_ime_state(window)->xic != ic) return;
    cjgui_linux_window_ime_state(window)->xic = NULL;
    cjgui_linux_window_ime_state(window)->ime_focused = 0;
    cjgui_linux_ime_clear_preedit(window);
    cjgui_linux_window_ime_state(window)->ime_attach_pending = 1;
    CJGUI_IME_LOG("IC destroyed window=0x%lx\n", cjgui_linux_window_ime_xid(window));
}

void cjgui_linux_ime_watch_servers(CjguiLinuxWindow *window) {
    // XIM defines the service directory on screen 0. Each CJGUI window has
    // its own Display. libX11 1.8.13 installs its instantiate filter only
    // on the first registered Display in the process, so subscribe directly
    // on each owned connection and let XOpenIM choose the configured service.
    cjgui_linux_window_ime_state(window)->ime_root = RootWindow(cjgui_linux_window_ime_display(window), 0);
    cjgui_linux_window_ime_state(window)->ime_servers = XInternAtom(cjgui_linux_window_ime_display(window), "XIM_SERVERS", False);
    XWindowAttributes attributes;
    if (XGetWindowAttributes(cjgui_linux_window_ime_display(window), cjgui_linux_window_ime_state(window)->ime_root, &attributes)) {
        XSelectInput(cjgui_linux_window_ime_display(window), cjgui_linux_window_ime_state(window)->ime_root, attributes.your_event_mask | PropertyChangeMask);
    }
}

static int cjgui_linux_ime_open(CjguiLinuxWindow *window) {
    if (cjgui_linux_window_ime_state(window)->xic != NULL) return 1;
    if (cjgui_linux_window_ime_state(window)->xim == NULL) {
        cjgui_linux_window_ime_state(window)->xim = XOpenIM(cjgui_linux_window_ime_display(window), NULL, NULL, NULL);
        if (cjgui_linux_window_ime_state(window)->xim == NULL) return 0;
        cjgui_linux_window_ime_state(window)->ime_im_destroy_cb = (XIMCallback){(XPointer)window, cjgui_linux_ime_im_destroyed};
        if (XSetIMValues(cjgui_linux_window_ime_state(window)->xim, XNDestroyCallback, &cjgui_linux_window_ime_state(window)->ime_im_destroy_cb, NULL) != NULL) {
            cjgui_linux_ime_close(window);
            return 0;
        }
    }

    XIMStyles *styles = NULL;
    XIMStyle chosen = 0;
    if (XGetIMValues(cjgui_linux_window_ime_state(window)->xim, XNQueryInputStyle, &styles, NULL) == NULL && styles != NULL) {
        for (unsigned int i = 0u; i < styles->count_styles; ++i) {
            XIMStyle style = styles->supported_styles[i];
            if ((style & XIMPreeditCallbacks) && (style & XIMStatusNothing)) {
                chosen = style;
                break;
            }
        }
    }
    if (styles != NULL) XFree(styles);
    if (chosen != 0) {
        cjgui_linux_window_ime_state(window)->ime_start_cb = (XIMCallback){(XPointer)window, (XIMProc)cjgui_linux_ime_preedit_start_cb};
        cjgui_linux_window_ime_state(window)->ime_done_cb = (XIMCallback){(XPointer)window, (XIMProc)cjgui_linux_ime_preedit_done_cb};
        cjgui_linux_window_ime_state(window)->ime_draw_cb = (XIMCallback){(XPointer)window, (XIMProc)cjgui_linux_ime_preedit_draw_cb};
        cjgui_linux_window_ime_state(window)->ime_caret_cb = (XIMCallback){(XPointer)window, (XIMProc)cjgui_linux_ime_preedit_caret_cb};
        cjgui_linux_window_ime_state(window)->ime_ic_destroy_cb = (XIMCallback){(XPointer)window, (XIMProc)cjgui_linux_ime_ic_destroyed};
        XVaNestedList preedit = XVaCreateNestedList(0, XNPreeditStartCallback, &cjgui_linux_window_ime_state(window)->ime_start_cb,
            XNPreeditDoneCallback, &cjgui_linux_window_ime_state(window)->ime_done_cb, XNPreeditDrawCallback, &cjgui_linux_window_ime_state(window)->ime_draw_cb,
            XNPreeditCaretCallback, &cjgui_linux_window_ime_state(window)->ime_caret_cb, NULL);
        if (preedit != NULL) {
            cjgui_linux_window_ime_state(window)->xic = XCreateIC(cjgui_linux_window_ime_state(window)->xim, XNInputStyle, chosen,
                XNClientWindow, cjgui_linux_window_ime_xid(window), XNFocusWindow, cjgui_linux_window_ime_xid(window),
                XNPreeditAttributes, preedit, XNDestroyCallback, &cjgui_linux_window_ime_state(window)->ime_ic_destroy_cb, NULL);
            XFree(preedit);
        }
    }
    if (cjgui_linux_window_ime_state(window)->xic == NULL) {
        cjgui_linux_ime_close(window);
        return 0;
    }

    Window focus = None;
    int revert = 0;
    XGetInputFocus(cjgui_linux_window_ime_display(window), &focus, &revert);
    cjgui_linux_ime_focus(window, focus == cjgui_linux_window_ime_xid(window));
    CJGUI_IME_LOG("IC created style=0x%lx focus=0x%lx ime_focused=%d window=0x%lx\n",
                  (unsigned long)chosen, (unsigned long)focus, cjgui_linux_window_ime_state(window)->ime_focused, cjgui_linux_window_ime_xid(window));
    return 1;
}

void cjgui_linux_ime_reconcile(CjguiLinuxWindow *window) {
    if (cjgui_linux_window_ime_state(window)->ime_closing || cjgui_linux_window_ime_destroyed(window) || !cjgui_linux_window_ime_state(window)->ime_attach_pending) return;
    cjgui_linux_window_ime_state(window)->ime_attach_pending = 0;
    if (!cjgui_linux_ime_open(window)) {
        CJGUI_IME_LOG("waiting for XIM service window=0x%lx\n", cjgui_linux_window_ime_xid(window));
    }
}

void cjgui_linux_ime_set_spot(CjguiLinuxWindow *window, double x, double y, double height) {
    if (window == NULL) return;
    if (cjgui_linux_window_ime_state(window)->ime_spot_valid && cjgui_linux_window_ime_state(window)->ime_spot_x == x && cjgui_linux_window_ime_state(window)->ime_spot_y == y &&
        cjgui_linux_window_ime_state(window)->ime_spot_height == height) return;
    cjgui_linux_window_ime_state(window)->ime_spot_x = x;
    cjgui_linux_window_ime_state(window)->ime_spot_y = y;
    cjgui_linux_window_ime_state(window)->ime_spot_height = height;
    cjgui_linux_window_ime_state(window)->ime_spot_valid = 1;
    if (getenv("CJGUI_IME_DEBUG")) {
        fprintf(stderr, "CJGUI_IME_SPOT x=%.1f y=%.1f h=%.1f focused=%d\n",
                x, y, height, cjgui_linux_window_ime_state(window)->ime_focused);
        fflush(stderr);
    }
    if (cjgui_linux_window_ime_state(window)->xic == NULL || cjgui_linux_window_ime_state(window)->ime_focused == 0) return;
    // ibus-x11 自己把 spot 从 client window 平移到 root（x11-ic 的
    // XTranslateCoordinates）；这里再预翻译会让候选窗多加一次窗口原点，
    // 滚动到下方字段后整窗落到屏幕外。XNSpotLocation 按窗口内像素发送。
    XPoint spot;
    spot.x = (short)(int)(x * cjgui_linux_window_ime_scale(window));
    spot.y = (short)(int)((y + height) * cjgui_linux_window_ime_scale(window));
    XVaNestedList preedit = XVaCreateNestedList(0, XNSpotLocation, &spot, NULL);
    if (preedit != NULL) {
        XSetICValues(cjgui_linux_window_ime_state(window)->xic, XNPreeditAttributes, preedit, NULL);
        XFree(preedit);
    }
}


XIC cjgui_linux_ime_context(CjguiLinuxWindow *window) { return cjgui_linux_window_ime_state(window)->xic; }
int cjgui_linux_ime_attach_pending(CjguiLinuxWindow *window) { return cjgui_linux_window_ime_state(window)->ime_attach_pending; }
int cjgui_linux_ime_has_preedit(CjguiLinuxWindow *window) {
    CjguiLinuxIme *ime = cjgui_linux_window_ime_state(window);
    return ime->ime_preedit_active || ime->ime_last_active;
}
int cjgui_linux_ime_is_composing(CjguiLinuxWindow *window) {
    CjguiLinuxIme *ime = cjgui_linux_window_ime_state(window);
    return ime->ime_preedit_active && ime->ime_preedit_length > 0u;
}
int cjgui_linux_ime_spot_needs_replay(CjguiLinuxWindow *window) {
    CjguiLinuxIme *ime = cjgui_linux_window_ime_state(window);
    return ime->ime_focused && ime->ime_preedit_active;
}
void cjgui_linux_ime_clear_published(CjguiLinuxWindow *window) {
    CjguiLinuxIme *ime = cjgui_linux_window_ime_state(window);
    ime->ime_last_active = 0;
    ime->ime_last_preedit_length = 0u;
    ime->ime_last_preedit[0] = '\0';
}
void cjgui_linux_ime_request_attach(CjguiLinuxWindow *window) {
    cjgui_linux_window_ime_state(window)->ime_attach_pending = 1;
}
void cjgui_linux_ime_begin_close(CjguiLinuxWindow *window) {
    cjgui_linux_window_ime_state(window)->ime_closing = 1;
}
void cjgui_linux_ime_observe_event(CjguiLinuxWindow *window, const XEvent *event) {
    CjguiLinuxIme *ime = cjgui_linux_window_ime_state(window);
    if (ime->xic == NULL && event->type == PropertyNotify &&
        event->xproperty.window == ime->ime_root && event->xproperty.atom == ime->ime_servers &&
        event->xproperty.state == PropertyNewValue) {
        ime->ime_attach_pending = 1;
    }
}
