#ifndef CJGUI_LINUX_WINDOW_X11_H
#define CJGUI_LINUX_WINDOW_X11_H

#include <X11/Xlib.h>

/* Private process-wide Xlib error probe and initial display scale policy. */
#if defined(__GNUC__)
#define CJGUI_WINDOW_PRIVATE __attribute__((visibility("hidden")))
#else
#define CJGUI_WINDOW_PRIVATE
#endif
CJGUI_WINDOW_PRIVATE void cjgui_linux_install_error_handlers(void);
CJGUI_WINDOW_PRIVATE void cjgui_linux_probe_begin(void);
CJGUI_WINDOW_PRIVATE int cjgui_linux_probe_end(Display *display);
CJGUI_WINDOW_PRIVATE int cjgui_linux_probe_error_code(void);
CJGUI_WINDOW_PRIVATE int cjgui_linux_resolve_scale_int(Display *display);
#undef CJGUI_WINDOW_PRIVATE

#endif
