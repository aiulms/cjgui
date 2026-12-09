/* cjgui_windows_renderer_app.c -- Windows 渲染器窗口宿主单元。
   原始输入环、WndProc、窗口类、窗口与设备创建入口、泵线程与消息循环、
   create/destroy 两阶段销毁。本单元独占 INITGUID 与 GUID 定义。 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#define INITGUID
#include <initguid.h>
#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwrite.h>
#include <dxgi.h>
#include <imm.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <winreg.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cjgui_windows_renderer_internal.h"

static CjguiInternalRendererStatus cjgui_windows_pump_entry(uint64_t token,
    uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent,
    uint64_t *outIdleWaitNs, int hasIdleOut); /* forward, L10290 */

#define CJGUI_WINDOWS_CLASS L"CjguiWindowsRendererWindowV1"
#define CJGUI_WINDOWS_TITLE L"CJGUI"
static INIT_ONCE g_windowClassOnce = INIT_ONCE_STATIC_INIT;
static BOOL g_windowClassReady = FALSE;

/* Keep key/IME/button boundaries intact while compressing adjacent geometry. */
static int raw_coalesce_geometry(CjguiWindowsRendererSession *s, uint32_t message,
    uint64_t wParam, int64_t lParam, int64_t modifiers, UINT lines) {
    if (s->rawTail == s->rawHead) return 0;
    CjguiWindowsRawRecord *last = &s->rawRing[
        (s->rawHead + CJGUI_WINDOWS_RAW_RING_CAPACITY - 1u) % CJGUI_WINDOWS_RAW_RING_CAPACITY];
    if (last->message != message || last->modifiers != modifiers) return 0;
    if (message == WM_MOUSEWHEEL) {
        if (last->lParam != lParam || last->wheelLines != lines ||
            last->wheelSceneVersion != s->acceptedScene.version ||
            last->wheelCoordinateEpoch != s->coordinateEpoch ||
            LOWORD(last->wParam) != LOWORD(wParam)) return 0;
        int before = (SHORT)HIWORD(last->wParam);
        int delta = (SHORT)HIWORD(wParam);
        int combined = before + delta;
        if ((before < 0) != (delta < 0) || combined < SHRT_MIN || combined > SHRT_MAX) return 0;
        last->wParam = MAKEWPARAM(LOWORD(wParam), (SHORT)combined);
        return 1;
    }
    if (message != WM_MOUSEMOVE && message != WM_SIZE) return 0;
    if (message == WM_SIZE && (last->wParam == SIZE_MINIMIZED || wParam == SIZE_MINIMIZED)) return 0;
    last->wParam = wParam;
    last->lParam = lParam;
    return 1;
}

static void raw_ring_push_slot(CjguiWindowsRendererSession *s, uint32_t message,
    uint64_t wParam, int64_t lParam, int64_t modifiers, int64_t imeSlot) {
    if (!s) return;
    UINT wheelLines = 3u;
    if (message == WM_MOUSEWHEEL) SystemParametersInfoW(SPI_GETWHEELSCROLLLINES, 0, &wheelLines, 0);
    EnterCriticalSection(&s->rawLock);
    s->dbgRawLog[s->dbgRawCount % 8u] = message;
    s->dbgRawCount += 1u;
    uint32_t next = (s->rawHead + 1u) % CJGUI_WINDOWS_RAW_RING_CAPACITY;
    if (raw_coalesce_geometry(s, message, wParam, lParam, modifiers, wheelLines)) {
        SetEvent(s->rawWakeEvent);
    } else if (next != s->rawTail) {
        s->rawRing[s->rawHead].message = message;
        s->rawRing[s->rawHead].wParam = wParam;
        s->rawRing[s->rawHead].lParam = lParam;
        s->rawRing[s->rawHead].modifiers = modifiers;
        s->rawRing[s->rawHead].imeSlot = imeSlot;
        s->rawRing[s->rawHead].wheelSceneVersion = message == WM_MOUSEWHEEL ? s->acceptedScene.version : 0;
        s->rawRing[s->rawHead].wheelCoordinateEpoch = message == WM_MOUSEWHEEL ? s->coordinateEpoch : 0;
        s->rawRing[s->rawHead].wheelLines = wheelLines;
        s->rawHead = next;
        SetEvent(s->rawWakeEvent);
    } else {
        s->rawDropped += 1u;
    }
    LeaveCriticalSection(&s->rawLock);
}

static void raw_ring_push(CjguiWindowsRendererSession *s, uint32_t message,
    uint64_t wParam, int64_t lParam, int64_t modifiers) {
    raw_ring_push_slot(s, message, wParam, lParam, modifiers, -1);
}

static int windows_source_install_blocks_edit(const CjguiWindowsRendererSession *s) {
    return s->rangeArmed && s->ownedTextSessionEnabled && s->sourceInstallPending &&
        s->sourceInstallBindingEpoch == s->ownedTextSessionBindingEpoch &&
        GetFocus() == s->hwnd && GetTickCount64() - s->sourceInstallStartedTick < 1000u;
}

/* 驱动线程专用：取一条原始输入；空返回 0。 */
static int raw_ring_pop(CjguiWindowsRendererSession *s, uint32_t *message,
    uint64_t *wParam, int64_t *lParam, int64_t *modifiers, int64_t *imeSlot) {
    int got = 0;
    EnterCriticalSection(&s->rawLock);
    if (s->rawHead != s->rawTail) {
        CjguiWindowsRawRecord *front = &s->rawRing[s->rawTail];
        /* Once an installed range is being replaced, keep later keyboard
           records in the raw FIFO until its owner confirms a range. This
           avoids attaching the next burst to an install that may be superseded. */
        const uint32_t kind = front->message;
        const int editing = kind == WM_CHAR || kind == WM_UNICHAR ||
            (kind == WM_KEYDOWN && (front->wParam == VK_BACK || front->wParam == VK_DELETE));
        /* A navigation barrier can legally hold 16 edits while its owner
           installs the new caret. Preserve later ones in the raw FIFO. */
        const int navigationFull = editing && s->navBarrierArmed && s->ownedTextSessionEnabled &&
            (s->navHoldCount >= CJGUI_WINDOWS_NAV_HOLD_CAPACITY ||
             s->navHoldBytes > CJGUI_WINDOWS_NAV_HOLD_BYTES - 16u);
        if (navigationFull)
            cjgui_win_trace(s, "raw_wait_navigation", kind, front->wParam,
                s->navHoldCount, s->navBarrierEpoch, s->rawHead, s->rawTail);
        if (editing && (navigationFull || windows_source_install_blocks_edit(s) ||
            (s->rangeArmed && !s->rangeClosed &&
             s->rangeClaimTail - s->rangeClaimHead >= CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY))) {
            LeaveCriticalSection(&s->rawLock);
            return 0;
        }
        int wheel = kind == WM_MOUSEWHEEL;
        int transferred = wheel ? cjgui_win_transfer_windows_wheel(s, front) : 1;
        if (!transferred) {
            LeaveCriticalSection(&s->rawLock);
            return 0;
        }
        /* Already transferred once above; do not dispatch this wheel twice. */
        if (message) *message = wheel ? 0u : s->rawRing[s->rawTail].message;
        if (wParam) *wParam = s->rawRing[s->rawTail].wParam;
        if (lParam) *lParam = s->rawRing[s->rawTail].lParam;
        if (modifiers) *modifiers = s->rawRing[s->rawTail].modifiers;
        if (imeSlot) *imeSlot = s->rawRing[s->rawTail].imeSlot;
        CjguiWindowsRawRecord *raw=&s->rawRing[s->rawTail];
        if (raw->message==WM_KEYDOWN || raw->message==WM_CHAR || raw->message==WM_UNICHAR)
            cjgui_win_trace(s,"raw_pop",raw->message,raw->wParam,(uint64_t)raw->lParam,
                (uint64_t)raw->modifiers,s->rawHead,s->rawTail);
        if (transferred == 1) s->rawTail = (s->rawTail + 1u) % CJGUI_WINDOWS_RAW_RING_CAPACITY;
        // All contiguous wheel records were frozen against one geometry.
        // Retire that batch before changing its coordinate epoch; later
        // pointer/navigation records then consume the resulting viewport.
        if (s->multilineViewportEpochPending &&
            (s->rawTail == s->rawHead || s->rawRing[s->rawTail].message != WM_MOUSEWHEEL)) {
            s->coordinateEpoch = cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
            s->multilineViewportEpochPending = 0u;
            cjgui_win_cancel_mouse_on_coordinate_change(s);
        }
        got = 1;
    }
    LeaveCriticalSection(&s->rawLock);
    return got;
}

static LRESULT CALLBACK cjgui_window_proc(HWND hwnd, UINT message,
    WPARAM wParam, LPARAM lParam) {
    CjguiWindowsRendererSession *s = (CjguiWindowsRendererSession *)GetWindowLongPtrW(
        hwnd, GWLP_USERDATA);
    if (message == WM_NCCREATE) {
        CREATESTRUCTW *create = (CREATESTRUCTW *)lParam;
        s = (CjguiWindowsRendererSession *)create->lpCreateParams;
        if (s) {
            s->hwnd = hwnd;
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR)s);
        }
        return TRUE;
    }
    if (!s) return DefWindowProcW(hwnd, message, wParam, lParam);
    if (message==WM_KEYDOWN || message==WM_KEYUP || message==WM_SYSKEYDOWN || message==WM_SYSKEYUP)
        cjgui_win_trace(s,"key",message,(uint64_t)wParam,(uint64_t)lParam,
            (uint64_t)cjgui_win_keyboard_modifiers(),(uint64_t)GetMessageExtraInfo(),
            ((uint64_t)(uintptr_t)GetKeyboardLayout(0)<<16)|(uint16_t)GetKeyState(VK_NUMLOCK));
    switch (message) {
        case WM_MOUSEWHEEL: {
            POINT point = { (LONG)(SHORT)LOWORD(lParam), (LONG)(SHORT)HIWORD(lParam) };
            if (!ScreenToClient(hwnd, &point)) return 0;
            raw_ring_push(s, message, (uint64_t)wParam,
                (int64_t)MAKELPARAM(point.x, point.y), cjgui_win_keyboard_modifiers());
            return 0;
        }
        case WM_CLOSE:
        case WM_SIZE:
        case WM_KILLFOCUS:
            raw_ring_push(s, (uint32_t)message, (uint64_t)wParam, (int64_t)lParam, 0);
            return 0;
        case WM_DPICHANGED: {
            /* lParam 是系统调用栈上的建议窗口矩形，不可跨线程记录：
               在此同步执行窗口重定位，再把 DPI/尺寸逻辑记为原始输入。 */
            const RECT *suggested = (const RECT *)(intptr_t)lParam;
            if (suggested) SetWindowPos(hwnd, NULL, suggested->left, suggested->top,
                suggested->right - suggested->left, suggested->bottom - suggested->top,
                SWP_NOACTIVATE | SWP_NOZORDER);
            raw_ring_push(s, (uint32_t)message, (uint64_t)wParam, 0, 0);
            return 0;
        }
        case WM_LBUTTONDOWN:
        case WM_LBUTTONDBLCLK:
        case WM_MOUSEMOVE:
        case WM_LBUTTONUP:
        case WM_CAPTURECHANGED:
        case WM_CANCELMODE:
        case WM_KEYDOWN:
        case WM_CHAR:
        case WM_UNICHAR:
        case WM_IME_STARTCOMPOSITION:
        case WM_IME_ENDCOMPOSITION:
            /* 只记录原始输入；修饰键在到达时刻冻结，随记录搬运，
               消费侧不再读取“当前”键盘状态。 */
            if (message == WM_IME_STARTCOMPOSITION)
                cjgui_win_position_windows_system_composition(s);
            raw_ring_push(s, (uint32_t)message, (uint64_t)wParam, (int64_t)lParam,
                cjgui_win_keyboard_modifiers());
            if (message == WM_IME_STARTCOMPOSITION || message == WM_IME_ENDCOMPOSITION ||
                message == WM_KILLFOCUS) {
                return DefWindowProcW(hwnd, message, wParam, lParam);
            }
            return 0;
        case WM_IME_COMPOSITION: {
            /* 产生点冻结：当场拥有 RESULTSTR/COMPSTR，后续只消费冻结字节。 */
            int64_t slot = cjgui_win_freeze_ime_composition(s, lParam);
            raw_ring_push_slot(s, (uint32_t)message, (uint64_t)wParam,
                (int64_t)lParam, cjgui_win_keyboard_modifiers(), slot);
            /* The system composition window displays preedit; RESULTSTR is
               consumed only by the frozen owner path. Never let the default
               IME window turn a result into a second WM_IME_CHAR/WM_CHAR edit. */
            LPARAM displayFlags = lParam & ~(LPARAM)(GCS_RESULTSTR |
                GCS_RESULTREADSTR | GCS_RESULTCLAUSE | GCS_RESULTREADCLAUSE);
            if (displayFlags || !lParam)
                return DefWindowProcW(hwnd, message, wParam, displayFlags);
            return 0;
        }
        case WM_IME_CHAR:
            if (s->ownedTextSessionEnabled) return 0;
            return DefWindowProcW(hwnd, message, wParam, lParam);
        case WM_SYSKEYDOWN:
        case WM_SYSKEYUP:
            /* 裸 ALT（上下文位=0，即无其他键同时按下）会让 DefWindowProc 进入
               系统菜单模式：其嵌套模态消息循环会卡住 owner 泵（实测：测试脚本
               向前台应用发送 ALT 解锁键后，应用回合停止推进、探针缝不再执行）。
               消费裸 ALT 的按下与抬起；带键组合（如 Alt+F4）仍走默认处理。 */
            if (wParam == VK_MENU && (lParam & (1 << 29)) == 0) return 0;
            break;
        case WM_APP + 0x351:
            if (wParam==0x43574735u) {
                WCHAR enabled[4]={0};
                if (GetEnvironmentVariableW(L"CJGUI_WINDOWS_ALLOW_DEVICE_FAULT_PROBE",enabled,4)==1 && enabled[0]==L'1')
                    s->controlledDeviceFault=1u;
            }
            return 0;
        case WM_ERASEBKGND:
            return 1; // D3D11 owns the client pixels.
        case WM_PAINT: {
            PAINTSTRUCT paint;
            BeginPaint(hwnd, &paint);
            cjgui_win_trace_startup_paint(s, "WM_PAINT", s->sceneVersion, s->width, s->height, 0u);
            EndPaint(hwnd, &paint);
            return 0;
        }
        case WM_NCDESTROY:
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
            s->hwnd = NULL;
            break;
    }
    return DefWindowProcW(hwnd, message, wParam, lParam);
}

static BOOL CALLBACK register_window_class(PINIT_ONCE once, PVOID parameter,
    PVOID *context) {
    (void)once; (void)parameter; (void)context;
    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW | CS_OWNDC;
    wc.lpfnWndProc = cjgui_window_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.hCursor = LoadCursorW(NULL, MAKEINTRESOURCEW(32512));
    /* GWLP_USERDATA 存会话指针，必须预留窗口附加字节；否则是堆越界写
       （实测在 ShowWindow 等系统回调路径随机崩溃）。 */
    wc.cbWndExtra = sizeof(LONG_PTR);
    wc.lpszClassName = CJGUI_WINDOWS_CLASS;
    g_windowClassReady = RegisterClassExW(&wc) != 0 || GetLastError() == ERROR_CLASS_ALREADY_EXISTS;
    return TRUE;
}

static CjguiInternalRendererStatus create_window_and_device(
    CjguiWindowsRendererSession *s, uint32_t clientWidth, uint32_t clientHeight) {
    if (!SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)) {
        DPI_AWARENESS_CONTEXT current = GetThreadDpiAwarenessContext();
        if (!AreDpiAwarenessContextsEqual(current, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2))
            return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    }
    if (!InitOnceExecuteOnce(&g_windowClassOnce, register_window_class, NULL, NULL) ||
        !g_windowClassReady) return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;

    uint32_t initialDpi = GetDpiForSystem();
    if (!initialDpi) initialDpi = 96u;
    double initialScale = (double)initialDpi / 96.0;
    double initialClientWidth = ceil((double)clientWidth * initialScale);
    double initialClientHeight = ceil((double)clientHeight * initialScale);
    if (initialClientWidth > LONG_MAX || initialClientHeight > LONG_MAX)
        return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    RECT rect = {0, 0, (LONG)initialClientWidth, (LONG)initialClientHeight};
    DWORD style = WS_OVERLAPPEDWINDOW;
    if (!AdjustWindowRectExForDpi(&rect, style, FALSE, 0, initialDpi))
        return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    s->hwnd = CreateWindowExW(0, CJGUI_WINDOWS_CLASS, CJGUI_WINDOWS_TITLE, style,
        CW_USEDEFAULT, CW_USEDEFAULT, rect.right - rect.left, rect.bottom - rect.top,
        NULL, NULL, GetModuleHandleW(NULL), s);
    if (!s->hwnd) return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    s->dpi = GetDpiForWindow(s->hwnd);
    if (!s->dpi) s->dpi = initialDpi;
    s->dpiEpoch = 1u;
    RECT clientRect;
    if (!GetClientRect(s->hwnd, &clientRect) || clientRect.right <= clientRect.left ||
        clientRect.bottom <= clientRect.top) {
        DestroyWindow(s->hwnd); s->hwnd = NULL;
        return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    }
    clientWidth = (uint32_t)(clientRect.right - clientRect.left);
    clientHeight = (uint32_t)(clientRect.bottom - clientRect.top);

    CjguiInternalRendererStatus status=cjgui_win_create_device_for_window(s,clientWidth,clientHeight);
    if (status!=CJGUI_INTERNAL_RENDERER_OK) {
        DestroyWindow(s->hwnd); s->hwnd=NULL; return status;
    }
    s->ownedImeContext = ImmCreateContext();
    if (!s->ownedImeContext) {
        DestroyWindow(s->hwnd);
        s->hwnd = NULL;
        cjgui_win_release_graphics(s);
        return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    }
    s->originalImeContext = ImmAssociateContext(s->hwnd, s->ownedImeContext);
    HIMC verifyImeContext = ImmGetContext(s->hwnd);
    int imeAssociated = verifyImeContext == s->ownedImeContext;
    if (verifyImeContext) ImmReleaseContext(s->hwnd, verifyImeContext);
    if (!imeAssociated) {
        (void)ImmAssociateContext(s->hwnd, s->originalImeContext);
        ImmDestroyContext(s->ownedImeContext);
        s->ownedImeContext = NULL;
        s->originalImeContext = NULL;
        DestroyWindow(s->hwnd);
        s->hwnd = NULL;
        cjgui_win_release_graphics(s);
        return CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
    }
    ShowWindow(s->hwnd, SW_SHOWNOACTIVATE);
    UpdateWindow(s->hwnd);
    // 新窗口主动取前台（等价 macOS activate）：前台锁下用 AttachThreadInput
    // 组合允许本进程把刚创建的窗口置前，否则隐藏/后台启动会让首屏不可见。
    {
        HWND foreground = GetForegroundWindow();
        DWORD foregroundThread = foreground ? GetWindowThreadProcessId(foreground, NULL) : 0u;
        DWORD appThread = GetWindowThreadProcessId(s->hwnd, NULL);
        DWORD currentThread = GetCurrentThreadId();
        if (foregroundThread && foregroundThread != currentThread)
            AttachThreadInput(currentThread, foregroundThread, TRUE);
        if (appThread && appThread != currentThread)
            AttachThreadInput(currentThread, appThread, TRUE);
        SetForegroundWindow(s->hwnd);
        BringWindowToTop(s->hwnd);
        SetActiveWindow(s->hwnd);
        SetFocus(s->hwnd);
        if (appThread && appThread != currentThread)
            AttachThreadInput(currentThread, appThread, FALSE);
        if (foregroundThread && foregroundThread != currentThread)
            AttachThreadInput(currentThread, foregroundThread, FALSE);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
static CjguiInternalRendererStatus pump_windows_messages(
    CjguiWindowsRendererSession *s, uint32_t timeoutMs,
    CjguiInternalRendererEvent *outEvent, uint64_t *outIdleWaitNs) {
    /* 驱动线程（任意 OS 线程）：先把原始输入环排空为 CJGUI 事件，再取首个；
       空且有预算时在唤醒事件上等待（UI 线程每条原始输入都会 signal）。
       零超时表示不等待，但已就绪的原始输入仍被搬运（与旧语义一致且更公平）。 */
    if (!outEvent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    cjgui_win_initialize_empty_event(outEvent);
    if (outIdleWaitNs) *outIdleWaitNs = 0;
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    s->lastPumpTid = GetCurrentThreadId();
    cjgui_win_start_pending_ime_successor(s);
    if (timeoutMs > 16u) timeoutMs = 16u;
    uint64_t started = cjgui_internal_renderer_owner_clock_ns();
    uint64_t busyStarted = started;
    uint32_t remaining = timeoutMs;
    for (;;) {
        uint32_t message = 0u;
        uint64_t wParam = 0u;
        int64_t lParam = 0;
        int64_t frozenModifiers = 0;
        int64_t imeSlot = -1;
        /* Keep room for a raw message that emits multiple events and IME/pointer
           terminals. Stop promptly even if the producer keeps filling the FIFO. */
        uint32_t rawBudget = CJGUI_WINDOWS_EVENT_CAPACITY;
        while (rawBudget-- > 0u &&
            s->eventCount < CJGUI_WINDOWS_EVENT_CAPACITY - 8u - s->pointerTerminalReservedSlots &&
            s->eventTextBytes <= CJGUI_WINDOWS_EVENT_TEXT_BUDGET - 2u * CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY &&
            raw_ring_pop(s, &message, &wParam, &lParam, &frozenModifiers, &imeSlot)) {
            cjgui_win_dispatch_raw_message(s, message, wParam, lParam, frozenModifiers,
                imeSlot);
            /* Scroll has already updated the accepted pixels. Present before
               preparing another set of bands under a continuous wheel burst. */
            if (s->multilineViewportPaintPending &&
                (message == 0u || (message == WM_KEYDOWN && (wParam == VK_NEXT || wParam == VK_PRIOR))))
                break;
        }
        /* ResizeBuffers can lose the device before the app begins staging its
           next scene. Resolve that obligation on this same UI thread before
           returning the resize/input event; scene setters cannot prepare on
           an invalid device. Recovery itself retains the accepted authority. */
        if (s->graphicsRecoveryPending) (void)cjgui_win_recover_graphics(s, 0);
        cjgui_win_retry_kept_ime_frozen(s);
        if (s->traceEnabled && s->textFlightCount) (void)cjgui_win_reap_text_flights(s);
        /* A ready owner event can settle a replacement ahead of a caretaker
           repaint. Resize still owes an immediate same-size snapshot. */
        CjguiInternalRendererStatus paint = CJGUI_INTERNAL_RENDERER_OK;
        if (s->resizePaintPending || s->pendingResizeWidth ||
            (!s->renderTarget && s->swapChain && s->device && !s->graphicsRecoveryPending) ||
            !s->eventCount || !windows_source_install_blocks_edit(s)) {
            paint = cjgui_win_refresh_windows_selection_paint(s);
        }
        CjguiInternalRendererStatus popped = cjgui_win_pop_event(s, outEvent);
        if (popped == CJGUI_INTERNAL_RENDERER_OK)
            return cjgui_win_finish_pump_work(s, busyStarted, popped);
        if (paint != CJGUI_INTERNAL_RENDERER_OK && paint != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING)
            return cjgui_win_finish_pump_work(s, busyStarted, paint);
        if (remaining == 0u) return cjgui_win_finish_pump_work(s, busyStarted, CJGUI_INTERNAL_RENDERER_OK);
        HANDLE waitHandles[2] = { s->rawWakeEvent, s->cmdWakeEvent };
        (void)cjgui_win_finish_pump_work(s, busyStarted, CJGUI_INTERNAL_RENDERER_OK);
        uint64_t waitStarted = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
        DWORD waited = MsgWaitForMultipleObjectsEx(2, waitHandles, remaining,
            QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        if (s->traceEnabled) {
            busyStarted = cjgui_internal_renderer_owner_clock_ns();
            DWORD self = GetCurrentThreadId();
            cjgui_win_trace(s, "pump_wait", s->traceCurrentCommandId, remaining,
                busyStarted - waitStarted,
                waited == WAIT_FAILED ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK,
                self, self);
        }
        if (waited == WAIT_FAILED) return cjgui_win_finish_pump_work(s, busyStarted, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR);
        if (WaitForSingleObject(s->pumpStopEvent, 0) == WAIT_OBJECT_0) {
            return cjgui_win_finish_pump_work(s, busyStarted, CJGUI_INTERNAL_RENDERER_OK);
        }
        MSG drained;
        while (PeekMessageW(&drained, NULL, 0, 0, PM_REMOVE)) {
            if (drained.message == WM_QUIT) {
                raw_ring_push(s, (uint32_t)WM_QUIT, 0u, 0, 0);
                continue;
            }
            cjgui_win_dispatch_observed_message(s, &drained);
        }
        cjgui_win_drain_dispatcher_commands(s, 1);
        if (outIdleWaitNs) {
            uint64_t now = cjgui_internal_renderer_owner_clock_ns();
            *outIdleWaitNs = now >= started ? now - started : 0u;
        }
        uint64_t now = cjgui_internal_renderer_owner_clock_ns();
        uint64_t spentMs = now >= started ? (now - started) / 1000000ull : 0ull;
        uint32_t nextRemaining = spentMs >= (uint64_t)timeoutMs ? 0u
            : (uint32_t)((uint64_t)timeoutMs - spentMs);
        /* The last pass uses the same input and paint ordering with no wait. */
        remaining = nextRemaining;
    }
}

static void windows_ensure_pump_input_attached(CjguiWindowsRendererSession *s) {
    if (!s || s->pumpThreadId == 0u) return;
    DWORD selfTid = GetCurrentThreadId();
    if (selfTid != s->pumpThreadId)
        (void)AttachThreadInput(s->pumpThreadId, selfTid, TRUE);
}

CjguiInternalRendererStatus cjgui_internal_renderer_pump_event_measured(
    uint64_t token, uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent,
    uint64_t *outIdleWaitNs) {
    return cjgui_windows_pump_entry(token, timeoutMs, outEvent, outIdleWaitNs, 1);
}

CjguiInternalRendererStatus cjgui_internal_renderer_pump_event(
    uint64_t token, uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent) {
    return cjgui_windows_pump_entry(token, timeoutMs, outEvent, NULL, 0);
}


static void destroy_ui_phase_a(CjguiWindowsRendererSession *s) {
    s->retiring = 1;
    cjgui_win_release_prepared_layout_job(s);
    /* The destroy command preflights every recovery transfer and ACK before
       setting retiring. Phase A never discards a held input record. */
    EnterCriticalSection(&s->cmdLock);
    for (uint32_t i = s->cmdTail; i != s->cmdHead;
         i = (i + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY) {
        CjguiWindowsCommand2 *queued = s->cmdRing[i % CJGUI_WINDOWS_CMD_RING_CAPACITY];
        if (queued && !queued->done && !queued->started) {
            queued->cancelled = 1;
        }
    }
    LeaveCriticalSection(&s->cmdLock);
    cjgui_win_cancel_mouse_gesture(s);
    cjgui_win_free_mouse_target(s);
    s->compositionGate = WINDOWS_COMPOSITION_GATE_RETIRING;
    s->compositionState = WINDOWS_COMPOSITION_RETIRED;
    s->compositionActive = 0u;
    s->pendingHighSurrogate = 0u;
    s->pendingHighSurrogateBindingEpoch = 0u;
    cjgui_win_clear_pending_owned_input(s);
    cjgui_win_range_disarm(s);
    cjgui_win_clear_pending_ime_successor(s);
    if (s->hwnd) {
        HIMC context = ImmGetContext(s->hwnd);
        if (context) {
            (void)ImmNotifyIME(context, NI_COMPOSITIONSTR, CPS_CANCEL, 0u);
            ImmReleaseContext(s->hwnd, context);
        }
        (void)ImmAssociateContext(s->hwnd, s->originalImeContext);
    }
    if (s->ownedImeContext) {
        ImmDestroyContext(s->ownedImeContext);
        s->ownedImeContext = NULL;
    }
    if (s->inputAttached && s->pumpThreadId != 0u && s->ownerThreadId != 0u &&
        s->pumpThreadId != s->ownerThreadId) {
        (void)AttachThreadInput(s->pumpThreadId, s->ownerThreadId, FALSE);
        s->inputAttached = 0;
    }
}

void cjgui_win_destroy_caller_phase_b(CjguiWindowsRendererSession *s) {
    /* 图形资源已在 UI 线程的 destroy 命令内释放；此处只收内存、句柄与槽位。 */
    EnterCriticalSection(&s->cmdLock);
    if (s->cmdWaiters) {
        /* pump 已 join；最后一个等待者负责内存收尾。不能按墙钟截止删锁。 */
        s->callerCleanupDeferred = 1u;
        LeaveCriticalSection(&s->cmdLock);
        return;
    }
    LeaveCriticalSection(&s->cmdLock);
    uint64_t phaseStarted=s->traceEnabled?cjgui_win_prep_clock_ns():0u;
    cjgui_win_free_hold(s);
    cjgui_win_deferred_clear(s);
    cjgui_win_recovery_clear(s);
    cjgui_win_ime_frozen_free_all(s);
    cjgui_win_nav_barrier_release(s, 0);
    cjgui_win_release_scene(&s->candidateScene);
    cjgui_win_release_scene(&s->acceptedScene);
    /* 私有准备图与退休图在会话销毁时全部释放：不留悬挂的槽位或字节。 */
    cjgui_win_release_scene(&s->preparationScene);
    cjgui_win_prep_release_scene_nodes(s->preparationIncoming, s->preparationNodeCount);
    free(s->preparationState);
    free(s->preparationFrozenActiveBody);
    s->preparationIncoming = NULL;
    s->preparationState = NULL;
    s->preparationFrozenActiveBody = NULL;
    /* pump 已 join 且没有 waiter：按原票逐单元完成真实释放与记账。
       节点/图数量仍受原硬上限约束；不借超时、清零或直接 bulk free 隐藏责任。 */
    while (s->preparationRetiringCount > 0u)
        (void)cjgui_win_prep_retire_unit(s);
    cjgui_win_prep_clear_active_fields(s);
    cjgui_win_prep_log("destroy_complete", s, 0u, 0u);
    for (uint32_t i=0;i<CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY;++i) cjgui_win_release_image_resource(&s->images[i]);
    for (uint32_t i = 0; i < s->textRunDeclarationCount; ++i)
        free(s->textRunDeclarations[i].encoded);
    free(s->proxyValueUtf8);
    free(s->pendingPngTransferIdentity);
    for (uint32_t i = 0; i < CJGUI_WINDOWS_EVENT_CAPACITY; ++i)
        free(s->eventTextPayloads[i]);
    free(s->formEventText);
    free(s->formEventTextLease);
    free(s->formEventTextPrev);
    s->formEventText = NULL;
    s->formEventTextLease = NULL;
    s->formEventTextPrev = NULL;
    free(s->compositionBaseUtf8);
    free(s->compositionExpectedOwnerUtf8);
    if (s->rawWakeEvent) CloseHandle(s->rawWakeEvent);
    if (s->pumpReadyEvent) CloseHandle(s->pumpReadyEvent);
    if (s->pumpStopEvent) CloseHandle(s->pumpStopEvent);
    if (s->cmdWakeEvent) CloseHandle(s->cmdWakeEvent);
    DeleteCriticalSection(&s->rawLock);
    DeleteCriticalSection(&s->cmdLock);
    if (s->traceEnabled) {
        uint64_t end=cjgui_win_prep_clock_ns(),index=s->traceCount;
        DWORD executing=GetCurrentThreadId();
        cjgui_win_trace(s,"prep_phase_b",0u,s->preparationRetiredGraphCount,
            end-phaseStarted,CJGUI_INTERNAL_RENDERER_OK,executing,s->pumpThreadId);
        fprintf(stderr,"CJGUI_WINDOWS_PHASE_B pid=%lu session=%llu generation=%llu index=%llu start_ns=%llu end_ns=%llu executing_tid=%lu ui_tid=%lu pump_running=%u waiters=%u active=%u retiring=%u live=%llu accounting_errors=%llu\n",
            (unsigned long)GetCurrentProcessId(),(unsigned long long)s->token,(unsigned long long)s->sessionGeneration,
            (unsigned long long)index,(unsigned long long)phaseStarted,(unsigned long long)end,
            (unsigned long)executing,(unsigned long)s->pumpThreadId,(unsigned)s->pumpThreadRunning,
            s->cmdWaiters,s->preparationActive,s->preparationRetiringCount,
            (unsigned long long)s->preparationLiveBytes,
            (unsigned long long)s->preparationRetireAccountingErrors);
    }
    /* The pump has joined and no dispatcher waiter remains. Preserve its last
       bounded rows, including the completed destroy command, before clearing
       the slot. Only the existing private diagnostic session requests this. */
    const char *traceProbe = getenv("PHAROS_WINDOWS_TEST_PROBE_FILE");
    if (s->traceEnabled && traceProbe && traceProbe[0]) {
        fprintf(stderr, "CJGUI_WINDOWS_TRACE_FINAL ui_thread=%llu total=%llu\n",
            (unsigned long long)s->pumpThreadId, (unsigned long long)s->traceCount);
        cjgui_win_trace_dump(s, stderr);
        fflush(stderr);
    }
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    memset(s, 0, sizeof(*s));
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
}


typedef struct CjguiWindowsPumpCtx {
    uint32_t timeoutMs;
    int hasIdleOut;
    CjguiInternalRendererEvent outEvent;
    uint64_t outIdleNs;
} CjguiWindowsPumpCtx;


static CjguiInternalRendererStatus cjgui_windows_pump_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsPumpCtx *ctx = (CjguiWindowsPumpCtx *)raw;
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t probeStarted = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    windows_ensure_pump_input_attached(s);
    cjgui_win_test_probe_tick(s);
    if (s->traceEnabled) {
        DWORD self = GetCurrentThreadId();
        cjgui_win_trace(s, "pump_probe", s->traceCurrentCommandId, 0u,
            cjgui_internal_renderer_owner_clock_ns() - probeStarted, 0u, self, self);
    }
    uint64_t idleNs = 0u;
    CjguiInternalRendererStatus st = pump_windows_messages(s, ctx->timeoutMs,
        &ctx->outEvent, ctx->hasIdleOut ? &idleNs : NULL);
    if (ctx->hasIdleOut) ctx->outIdleNs = idleNs;
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_pump_entry(uint64_t token,
    uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent,
    uint64_t *outIdleWaitNs, int hasIdleOut) {
    if (!outEvent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPumpCtx *ctx =
        (CjguiWindowsPumpCtx *)calloc(1u, sizeof(CjguiWindowsPumpCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->timeoutMs = timeoutMs;
    ctx->hasIdleOut = hasIdleOut;
    {
        CjguiWindowsRendererSession *hold = cjgui_win_find_session(token);
        if (hold) {
            EnterCriticalSection(&hold->cmdLock);
            CjguiWindowsCommand2 *front = NULL;
            if (hold->cmdHoldCount > 0u) {
                front = hold->cmdHold[hold->cmdHoldHead %
                    CJGUI_WINDOWS_CMD_HOLD_CAPACITY];
            }
            if (front && front->kind == CJGUI_WINDOWS_CMD_PUMP && front->done) {
                CjguiWindowsPumpCtx *retained = (CjguiWindowsPumpCtx *)front->ctx;
                hold->cmdHoldHead = (hold->cmdHoldHead + 1u) %
                    CJGUI_WINDOWS_CMD_HOLD_CAPACITY;
                hold->cmdHoldCount -= 1u;
                LeaveCriticalSection(&hold->cmdLock);
                if (retained) *outEvent = retained->outEvent;
                if (hasIdleOut && outIdleWaitNs) *outIdleWaitNs = 0u;
                if (front->ctxFree) front->ctxFree(front->ctx);
                if (front->doneEvent) CloseHandle(front->doneEvent);
                free(front);
                free(ctx);
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            LeaveCriticalSection(&hold->cmdLock);
        }
    }
    uint64_t cmdId = 0u;
    uint32_t waitMs = (timeoutMs > 16u ? 16u : timeoutMs) +
        CJGUI_WINDOWS_CMD_TIMEOUT_MS;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "pump_event",
        CJGUI_WINDOWS_CMD_PUMP, cjgui_windows_pump_proc, ctx,
        cjgui_win_free_ctx, waitMs, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outEvent = ctx->outEvent;
        if (hasIdleOut && outIdleWaitNs) *outIdleWaitNs = ctx->outIdleNs;
    }
    /* 与其余 wrapper 同约定：TIMEOUT 的 ctx 已由核心经 ctxFree 释放，
       IN_FLIGHT 的 ctx 归 hold/reap；此处只释放其余失败与成功。 */
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}


static CjguiInternalRendererStatus cjgui_windows_destroy_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)raw;
    if (s->retiring) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    if (s->presentReceipt.ticketId) {
        ++s->presentTicketDestroyRefusedCount;
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    CjguiInternalRendererStatus flightStatus = cjgui_win_drain_text_flights(s, 5000u);
    if (flightStatus != CJGUI_INTERNAL_RENDERER_OK) return flightStatus;
    if (s->sourceInstallPending) {
        CjguiInternalRendererStatus settled = cjgui_win_finish_source_install_impl(s->token,
            s->sourceInstallRequestId, CJGUI_WINDOWS_FINISH_CLOSED, 0u);
        if (settled != CJGUI_INTERNAL_RENDERER_OK) return settled;
    } else if (!cjgui_win_nav_barrier_stash_to_recovery(s, CJGUI_WINDOWS_INSTALL_OUTCOME_CLOSED)) {
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    if (!cjgui_win_recover_pending_ime_successor(s, CJGUI_WINDOWS_INSTALL_OUTCOME_CLOSED))
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    for (uint32_t i = 0u; i < CJGUI_WINDOWS_IME_FROZEN_CAPACITY; ++i) {
        CjguiWindowsImeFrozen *f = &s->imeFrozen[i];
        if (!f->used) continue;
        if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME,
            CJGUI_WINDOWS_INSTALL_OUTCOME_CLOSED, s->deferredNextId++,
            f->bindingEpoch, s->sourceInstallRequestId, 3u,
            f->resultText, f->resultBytes, f->markedText, f->markedBytes,
            0, 1u, f->compositionId, 0u, f->cursor16))
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        uint32_t slot = (s->recoveryHead + s->recoveryCount - 1u) % CJGUI_WINDOWS_RECOVERY_CAPACITY;
        s->recoverySlots[slot].handledParts = (uint32_t)f->handledFlags;
        cjgui_win_ime_frozen_free_slot(s, (int64_t)i);
    }
    if (s->recoveryCount) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    /* 仍活跃的私有准备也归这次关闭负责；先在其 UI owner 上退休同一票，
       pump join 后的 caller phase-B 才完成释放。失败不清图、不发完成。 */
    if (s->preparationActive) {
        CjguiInternalRendererStatus cancelled =
            cjgui_win_cancel_composable_preparation_impl(s->token, s->preparationId);
        if (cancelled != CJGUI_INTERNAL_RENDERER_OK) return cancelled;
    }
    destroy_ui_phase_a(s);
    cjgui_win_release_graphics(s);
    cjgui_win_fail_queued(s);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    cjgui_win_g_testDestroyExecTid = GetCurrentThreadId();
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cjgui_windows_stop_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)raw;
    raw_ring_push(s, (uint32_t)WM_QUIT, 0u, 0, 0);
    SetEvent(s->rawWakeEvent);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void cjgui_windows_enqueue_stop(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || s->retiring || s->pumpThreadId == 0u || !s->pumpThreadRunning) return;
    CjguiWindowsCommand2 *cmd =
        (CjguiWindowsCommand2 *)calloc(1u, sizeof(CjguiWindowsCommand2));
    if (!cmd) return;
    cmd->token = token;
    cmd->generation = s->sessionGeneration;
    cmd->kind = CJGUI_WINDOWS_CMD_STOP;
    cmd->apiName[0] = 's'; cmd->apiName[1] = 't'; cmd->apiName[2] = 'o';
    cmd->apiName[3] = 'p'; cmd->apiName[4] = '\0';
    cmd->proc = cjgui_windows_stop_proc;
    cmd->callerTid = GetCurrentThreadId();
    cmd->fireAndForget = 1;
    EnterCriticalSection(&s->cmdLock);
    if (s->retiring || cjgui_win_cmd_ring_full_locked(s)) {
        LeaveCriticalSection(&s->cmdLock);
        free(cmd);
        return;
    }
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    cmd->commandId = ++s->cmdNextId;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    s->cmdRing[s->cmdHead % CJGUI_WINDOWS_CMD_RING_CAPACITY] = cmd;
    s->cmdHead = (s->cmdHead + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
    SetEvent(s->cmdWakeEvent);
    LeaveCriticalSection(&s->cmdLock);
}

static DWORD WINAPI pump_thread_main(LPVOID param) {
    CjguiWindowsRendererSession *s = (CjguiWindowsRendererSession *)param;
    s->pumpThreadId = GetCurrentThreadId();
    /* 窗口与其消息队列归属本线程；D3D 设备同线程创建以保持归属一致。 */
    uint64_t createStarted = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    CjguiInternalRendererStatus status =
        create_window_and_device(s, s->pendingCreateWidth, s->pendingCreateHeight);
    if (s->traceEnabled)
        cjgui_win_trace(s, "ui_create", 0u, 0u,
            cjgui_internal_renderer_owner_clock_ns() - createStarted, status,
            GetCurrentThreadId(), GetCurrentThreadId());
    s->pumpThreadStatus = status;
    SetEvent(s->pumpReadyEvent);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return 1;
    MSG message;
    HANDLE waitHandles[2] = { s->pumpStopEvent, s->cmdWakeEvent };
    /* This loop waits INFINITE while idle, so a probe request written when the
       app is not otherwise turning is never consumed -- the earlier "the loop
       keeps running while idle" note was wrong and the 252k variant failed on
       it. When the test channel is armed, poll at a bounded cadence instead. The
       product path is untouched: without PHAROS_WINDOWS_TEST_PROBE_FILE the
       timeout stays INFINITE, so an idle app wakes exactly as before. */
    const DWORD probePollMs = getenv("PHAROS_WINDOWS_TEST_PROBE_FILE") ? 15u : INFINITE;
    for (;;) {
        DWORD wait = MsgWaitForMultipleObjectsEx(2, waitHandles, probePollMs,
            QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        if (wait == WAIT_OBJECT_0) break;
        if (wait == WAIT_FAILED) {
            s->pumpThreadStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            break;
        }
        while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) {
                /* 线程消息（含 PostThreadMessage 的停止语义）记为原始退出，由
                   驱动侧转为 APPLICATION_EXIT_REQUESTED 事件。 */
                raw_ring_push(s, (uint32_t)WM_QUIT, 0u, 0, 0);
                continue;
            }
            cjgui_win_dispatch_observed_message(s, &message);
        }
        cjgui_win_drain_dispatcher_commands(s, 0);
        /* 探针服务点：探针原先只在 owner 驱动的 pump 里被读，而 owner 空闲时
           没有 pump，写下的请求永远不被消费（252k 档因此报仪器缺失）。窗口
           线程的消息循环即使空闲也持续运行——前提是上面的等待在探针武装时用
           有限超时轮询，否则它同样阻塞在 INFINITE 上；未设置
           PHAROS_WINDOWS_TEST_PROBE_FILE 时等待仍是 INFINITE、函数首行即返回，
           产品路径零开销。两个服务点并发时由 windows_test_probe_tick 的单消费者
           声明保证不会交错读写同一个请求文件。 */
        cjgui_win_test_probe_tick(s);
    }
    /* 在窗口线程拆窗口；D3D 资源由驱动侧 destroy 在 join 后释放。 */
    if (s->hwnd) {
        uint64_t destroyStarted = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
        DestroyWindow(s->hwnd);
        s->hwnd = NULL;
        if (s->traceEnabled)
            cjgui_win_trace(s, "ui_window_destroy", 0u, 0u,
                cjgui_internal_renderer_owner_clock_ns() - destroyStarted, 0u,
                GetCurrentThreadId(), GetCurrentThreadId());
    }
    return 0;
}

uint64_t cjgui_internal_renderer_create(const CjguiInternalRendererConfig *config,
    CjguiInternalRendererStatus *outStatus) {
    if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!config) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    CjguiWindowsRendererSession *s = NULL;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    for (uint32_t i = 0; i < CJGUI_WINDOWS_SESSION_CAPACITY; ++i) {
        if (!cjgui_win_g_sessions[i].occupied) { s = &cjgui_win_g_sessions[i]; break; }
    }
    if (s) {
        memset(s, 0, sizeof(*s));
        s->occupied = 1;
        const char *trace=getenv("CJGUI_WINDOWS_TRACE_TIMING");
        s->traceEnabled=trace && !strcmp(trace,"1");
        const char *paintTrace = getenv("CJGUI_WINDOWS_STARTUP_PAINT_TRACE");
        s->startupPaintTrace = paintTrace && !strcmp(paintTrace, "1");
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    if (!s) {
        if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL;
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    }
    InitializeCriticalSection(&s->rawLock);
    InitializeCriticalSection(&s->cmdLock);
    s->rawWakeEvent = CreateEventW(NULL, FALSE, FALSE, NULL);
    s->pumpStopEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
    s->pumpReadyEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
    s->cmdWakeEvent = CreateEventW(NULL, FALSE, FALSE, NULL);
    s->cmdHead = 0u;
    s->cmdTail = 0u;
    s->retiring = 0;
    if (!s->rawWakeEvent || !s->pumpStopEvent || !s->pumpReadyEvent || !s->cmdWakeEvent) {
        if (s->rawWakeEvent) CloseHandle(s->rawWakeEvent);
        if (s->pumpStopEvent) CloseHandle(s->pumpStopEvent);
        if (s->pumpReadyEvent) CloseHandle(s->pumpReadyEvent);
        if (s->cmdWakeEvent) CloseHandle(s->cmdWakeEvent);
        DeleteCriticalSection(&s->cmdLock);
        DeleteCriticalSection(&s->rawLock);
        memset(s, 0, sizeof(*s));
        if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    }
    s->token = (uint64_t)InterlockedIncrement64(&cjgui_win_g_nextSessionToken);
    if (s->token == 0) s->token = (uint64_t)InterlockedIncrement64(&cjgui_win_g_nextSessionToken);
    s->sessionGeneration = cjgui_win_next_positive_counter(&cjgui_win_g_nextSessionGeneration);
    s->coordinateEpoch = cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
    /* 0 is this bridge's only "no native focus" value. UINT64_MAX is the
       Cangjie wire's -1 and must never be stored as a node id or forwarded. */
    s->focusedNodeId = 0u;
    s->focusedResourceId = -1;
    s->ownedTextSessionResourceId = -1;
    s->clearRed = config->clearColorRed;
    s->clearGreen = config->clearColorGreen;
    s->clearBlue = config->clearColorBlue;
    s->clearAlpha = config->clearColorAlpha;
    s->caretNodeId = -1;
    s->pendingCreateWidth = config->windowWidth ? config->windowWidth : 960;
    s->pendingCreateHeight = config->windowHeight ? config->windowHeight : 640;
    s->pumpThreadStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    s->pumpThread = CreateThread(NULL, 0, pump_thread_main, s, 0, &s->pumpThreadId);
    if (!s->pumpThread) {
        CloseHandle(s->rawWakeEvent);
        CloseHandle(s->pumpStopEvent);
        CloseHandle(s->pumpReadyEvent);
        CloseHandle(s->cmdWakeEvent);
        DeleteCriticalSection(&s->cmdLock);
        DeleteCriticalSection(&s->rawLock);
        memset(s, 0, sizeof(*s));
        if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    }
    s->pumpThreadRunning = 1;
    DWORD ready = WaitForSingleObject(s->pumpReadyEvent, 30000u);
    if (ready != WAIT_OBJECT_0 || s->pumpThreadStatus != CJGUI_INTERNAL_RENDERER_OK) {
        DWORD code = (ready == WAIT_OBJECT_0) ? (DWORD)s->pumpThreadStatus
            : (DWORD)CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
        SetEvent(s->pumpStopEvent);
        WaitForSingleObject(s->pumpThread, 5000u);
        CloseHandle(s->pumpThread);
        CloseHandle(s->rawWakeEvent);
        CloseHandle(s->pumpStopEvent);
        CloseHandle(s->pumpReadyEvent);
        CloseHandle(s->cmdWakeEvent);
        cjgui_win_release_graphics(s);
        DeleteCriticalSection(&s->cmdLock);
        DeleteCriticalSection(&s->rawLock);
        memset(s, 0, sizeof(*s));
        if (outStatus) *outStatus = (CjguiInternalRendererStatus)code;
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    }
    s->ownerThreadId = GetCurrentThreadId();
    if (s->pumpThreadId != 0u && s->pumpThreadId != s->ownerThreadId) {
        if (AttachThreadInput(s->pumpThreadId, s->ownerThreadId, TRUE))
            s->inputAttached = 1;
    }
    if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_OK;
    return s->token;
}

static CjguiInternalRendererStatus finish_destroy_admission(uint64_t token, CjguiInternalRendererStatus st) {
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (s) s->presentClosing = 0u;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_destroy(uint64_t token) {
    CjguiWindowsRendererSession *route = cjgui_win_find_session(token);
    if (!route) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    DWORD caller = GetCurrentThreadId();
    if (route->pumpThreadId != 0u && caller == route->pumpThreadId) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    route = cjgui_win_find_session(token);
    if (!route || route->presentClosing) {
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (route->presentReceipt.ticketId) {
        ++route->presentTicketDestroyRefusedCount;
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    route->presentClosing = 1u;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    if (!route->pumpThreadRunning || route->pumpThreadId == 0u) {
        if (route->retiring) return finish_destroy_admission(token, CJGUI_INTERNAL_RENDERER_INVALID_SESSION);
        /* A stopped/unavailable pump changes dispatch, not transfer ownership.
           Use the same preflight and GPU release as the live-pump branch. */
        CjguiInternalRendererStatus closeStatus = cjgui_windows_destroy_proc(route, NULL);
        if (closeStatus != CJGUI_INTERNAL_RENDERER_OK) return finish_destroy_admission(token, closeStatus);
        cjgui_win_destroy_caller_phase_b(route);
        return finish_destroy_admission(token, CJGUI_INTERNAL_RENDERER_OK);
    }
    HANDLE pumpThread = route->pumpThread;
    HANDLE pumpStop = route->pumpStopEvent;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "destroy",
        CJGUI_WINDOWS_CMD_DESTROY, cjgui_windows_destroy_proc, NULL, NULL,
        120000u, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_OK) return finish_destroy_admission(token, st);
    SetEvent(pumpStop);
    if (WaitForSingleObject(pumpThread, 30000u) != WAIT_OBJECT_0) {
        return finish_destroy_admission(token, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR);
    }
    if (route->traceEnabled) {
        fprintf(stderr,"CJGUI_WINDOWS_PUMP_JOIN pid=%lu session=%llu generation=%llu clock_ns=%llu executing_tid=%lu ui_tid=%lu wait_result=%lu\n",
            (unsigned long)GetCurrentProcessId(),(unsigned long long)route->token,
            (unsigned long long)route->sessionGeneration,(unsigned long long)cjgui_win_prep_clock_ns(),
            (unsigned long)GetCurrentThreadId(),(unsigned long)route->pumpThreadId,(unsigned long)WAIT_OBJECT_0);
    }
    CloseHandle(pumpThread);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return finish_destroy_admission(token, CJGUI_INTERNAL_RENDERER_INVALID_SESSION);
    cjgui_win_destroy_caller_phase_b(s);
    return finish_destroy_admission(token, CJGUI_INTERNAL_RENDERER_OK);
}

uint32_t cjgui_internal_renderer_occupied_session_count(void) {
    uint32_t count = 0;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    for (uint32_t i = 0; i < CJGUI_WINDOWS_SESSION_CAPACITY; ++i) count += cjgui_win_g_sessions[i].occupied ? 1u : 0u;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return count;
}

void cjgui_internal_renderer_request_application_stop(void) {
    /* 停止语义投到各会话的 dispatcher 命令，不再对任意调用线程 PostQuitMessage。 */
    uint64_t tokens[CJGUI_WINDOWS_SESSION_CAPACITY];
    uint32_t count = 0u;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    for (uint32_t i = 0; i < CJGUI_WINDOWS_SESSION_CAPACITY; ++i) {
        if (cjgui_win_g_sessions[i].occupied && cjgui_win_g_sessions[i].pumpThreadId != 0u &&
            !cjgui_win_g_sessions[i].retiring) {
            tokens[count++] = cjgui_win_g_sessions[i].token;
        }
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    for (uint32_t i = 0u; i < count; ++i) cjgui_windows_enqueue_stop(tokens[i]);
}
