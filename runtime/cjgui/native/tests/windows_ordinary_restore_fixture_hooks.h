#ifndef CJGUI_WIN_RESTORE_FIXTURE_HOOKS_H
#define CJGUI_WIN_RESTORE_FIXTURE_HOOKS_H
/* Included by cjgui_windows_renderer_internal.h after the system headers for
   every renderer TU compiled with CJGUI_WIN_RESTORE_FIXTURE_HOOKS. The six
   observation functions are implemented by windows_ordinary_restore_paint_test.o
   and call the real system APIs themselves, so this header is never included by
   that test translation unit. */
void *observe_calloc(size_t n, size_t size);
void observe_free(void *p);
HANDLE observe_create_event(LPSECURITY_ATTRIBUTES a, BOOL manual, BOOL initial, LPCWSTR name);
BOOL observe_close_handle(HANDLE h);
DWORD observe_wait(HANDLE h, DWORD ms);
DWORD observe_thread_id(void);
#define calloc observe_calloc
#define free observe_free
#define CreateEventW observe_create_event
#define CloseHandle observe_close_handle
#define WaitForSingleObject observe_wait
#define GetCurrentThreadId observe_thread_id
#endif
