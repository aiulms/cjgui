#ifndef CJGUI_WIN_PREP_CLOSE_FIXTURE_HOOKS_H
#define CJGUI_WIN_PREP_CLOSE_FIXTURE_HOOKS_H
/* Included by cjgui_windows_renderer_internal.h for the scene TU only. Receives
   the original windows_prep_log_ticket fprintf stream; observe_fprintf lives in
   windows_preparation_close_test.o and calls the real stdio functions. */
#include <stdio.h>
int observe_fprintf(FILE *stream, const char *format, ...);
#define fprintf observe_fprintf
#endif
