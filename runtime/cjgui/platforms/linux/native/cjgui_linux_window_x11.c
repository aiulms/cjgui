#include "cjgui_linux_window_x11.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// ---------------------------------------------------------------------------
// Xlib 错误处理（进程级）
// ---------------------------------------------------------------------------

static unsigned long g_x_error_count = 0;   // 异步错误累计（诊断用）
static int g_x_probe_active = 0;            // 是否处于"必须知道成败"的探测区间
static int g_x_probe_hit = 0;               // 探测区间内是否发生过错误
static int g_x_probe_code = 0;              // 探测区间内第一条错误的错误码

static int cjgui_linux_x_error_handler(Display *display, XErrorEvent *event) {
    char text[256];
    text[0] = '\0';
    XGetErrorText(display, event->error_code, text, (int)sizeof(text));
    g_x_error_count += 1;
    if (g_x_probe_active != 0) {
        if (g_x_probe_hit == 0) {
            g_x_probe_code = (int)event->error_code;
        }
        g_x_probe_hit = 1;
    }
    fprintf(stderr,
            "[cjgui-linux-window] X11 error #%lu: code=%d (%s) request=%d.%d resource=0x%lx\n",
            g_x_error_count, (int)event->error_code, text, (int)event->request_code,
            (int)event->minor_code, (unsigned long)event->resourceid);
    fflush(stderr);
    return 0;   // 不让默认 handler 终止进程；错误已记录
}

static int cjgui_linux_x_io_error_handler(Display *display) {
    (void)display;
    // 连接断了就没有可恢复的路径：留下可读日志，返回后由 Xlib 结束进程。
    fputs("[cjgui-linux-window] X11 I/O error: display connection lost\n", stderr);
    fflush(stderr);
    return 0;
}

void cjgui_linux_install_error_handlers(void) {
    XSetErrorHandler(cjgui_linux_x_error_handler);
    XSetIOErrorHandler(cjgui_linux_x_io_error_handler);
}

void cjgui_linux_probe_begin(void) {
    g_x_probe_active = 1;
    g_x_probe_hit = 0;
    g_x_probe_code = 0;
}

// 返回 1 表示区间内发生过 X11 错误。XSync 保证异步错误已经递到 handler。
int cjgui_linux_probe_end(Display *display) {
    XSync(display, False);
    g_x_probe_active = 0;
    return g_x_probe_hit;
}

int cjgui_linux_probe_error_code(void) {
    return g_x_probe_code;
}

// ---------------------------------------------------------------------------
// DPR（整数 1x/2x）
// ---------------------------------------------------------------------------

// 从资源管理器字符串里找 "Xft.dpi: <number>"。
static int cjgui_linux_lookup_dpi(const char *resources, double *out_dpi) {
    if (resources == NULL || out_dpi == NULL) {
        return 0;
    }
    const char *cursor = resources;
    while (*cursor != '\0') {
        const char *line_end = strchr(cursor, '\n');
        size_t line_length = (line_end != NULL) ? (size_t)(line_end - cursor) : strlen(cursor);
        if (line_length > 7u && strncmp(cursor, "Xft.dpi", 7u) == 0) {
            size_t i = 7u;
            while (i < line_length && (cursor[i] == ' ' || cursor[i] == '\t' || cursor[i] == ':')) {
                i += 1u;
            }
            char number[32];
            size_t n = 0;
            while (i < line_length && n + 1u < sizeof(number) &&
                   ((cursor[i] >= '0' && cursor[i] <= '9') || cursor[i] == '.')) {
                number[n] = cursor[i];
                n += 1u;
                i += 1u;
            }
            number[n] = '\0';
            if (n > 0) {
                double value = strtod(number, NULL);
                if (value > 0.0) {
                    *out_dpi = value;
                    return 1;
                }
            }
        }
        if (line_end == NULL) {
            break;
        }
        cursor = line_end + 1;
    }
    return 0;
}

// 第一阶段只支持整数 1x/2x：GDK_SCALE 优先（工具包显式覆盖），否则 Xft.dpi/96
// 四舍五入，最后夹到 [1, 2]。
int cjgui_linux_resolve_scale_int(Display *display) {
    int scale = 0;
    const char *gdk_scale = getenv("GDK_SCALE");
    if (gdk_scale != NULL && *gdk_scale != '\0') {
        long value = strtol(gdk_scale, NULL, 10);
        if (value >= 1) {
            scale = (int)value;
        }
    }
    if (scale == 0) {
        double dpi = 0.0;
        if (cjgui_linux_lookup_dpi(XResourceManagerString(display), &dpi) != 0) {
            scale = (int)((dpi + 48.0) / 96.0);
        }
    }
    if (scale < 1) {
        scale = 1;
    }
    if (scale > 2) {
        scale = 2;
    }
    return scale;
}
