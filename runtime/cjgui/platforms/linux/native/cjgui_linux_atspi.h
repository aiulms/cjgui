// Internal Linux AT-SPI bridge; all calls and owner callbacks run on the owner
// thread. No native handles or protocol details are exposed in the CJGUI ABI.
#ifndef CJGUI_LINUX_ATSPI_H
#define CJGUI_LINUX_ATSPI_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CjguiLinuxAtspi CjguiLinuxAtspi;

typedef struct CjguiLinuxAtspiIdentity {
    uint64_t window_token;
    uint64_t node_id;
    // Provider-created identity, never reused during this process, including
    // across accessibility bus reconnects. Owner checks the other fields too.
    uint64_t incarnation;
    int64_t binding_generation;
    int64_t resource_id;
    uint32_t node_kind;
    const char *binding_key;
} CjguiLinuxAtspiIdentity;

enum {
    CJGUI_ATSPI_ENABLED = 1u << 0,
    CJGUI_ATSPI_FOCUSABLE = 1u << 1,
    CJGUI_ATSPI_FOCUSED = 1u << 2,
    CJGUI_ATSPI_VISIBLE = 1u << 3,
    CJGUI_ATSPI_SHOWING = 1u << 4,
    CJGUI_ATSPI_CHECKABLE = 1u << 5,
    CJGUI_ATSPI_CHECKED = 1u << 6,
    CJGUI_ATSPI_SELECTED = 1u << 7,
    CJGUI_ATSPI_TEXT = 1u << 8,
    CJGUI_ATSPI_EDITABLE = 1u << 9,
    CJGUI_ATSPI_ACTION = 1u << 10,
    // The node implements EditableText even while its current state is locked.
    CJGUI_ATSPI_EDITABLE_TEXT = 1u << 11
};

typedef struct CjguiLinuxAtspiNode {
    // incarnation is allocated by the provider; set it to 0 on publish.
    CjguiLinuxAtspiIdentity id;
    // Zero means direct child of this window. Parent must be present in this
    // same accepted snapshot; input order defines sibling order.
    uint64_t parent_node_id;
    // Numeric AT-SPI role for this node and flags defined above.
    uint32_t role, flags;
    const char *name;
    const char *text;
    size_t text_length; // UTF-8 bytes, excluding NUL
    // Text coordinates are UTF-16 offsets; -1 means not available.
    int32_t caret_utf16, anchor_utf16;
    // Rectangles already account for clipping and use device pixels.
    int32_t screen_x, screen_y, window_x, window_y, width, height;
} CjguiLinuxAtspiNode;

typedef struct CjguiLinuxAtspiWindow {
    uint64_t token;
    const char *title;
    int32_t screen_x, screen_y, width, height;
    const CjguiLinuxAtspiNode *nodes;
    uint32_t node_count;
    // AT-SPI STATE_ACTIVE for this window (toolkit activation fact).
    uint32_t active;
} CjguiLinuxAtspiWindow;

typedef enum CjguiLinuxAtspiCommandKind {
    CJGUI_ATSPI_FOCUS = 1,
    CJGUI_ATSPI_PRESS = 2,
    CJGUI_ATSPI_SET_SELECTION = 3,
    CJGUI_ATSPI_REPLACE = 4
} CjguiLinuxAtspiCommandKind;

typedef struct CjguiLinuxAtspiCommand {
    CjguiLinuxAtspiIdentity id;
    CjguiLinuxAtspiCommandKind kind;
    // For selection: anchor/caret; for replacement: start/end. UTF-16.
    uint32_t start_utf16, end_utf16;
    const char *replacement;
    size_t replacement_length; // UTF-8 bytes
} CjguiLinuxAtspiCommand;

// Synchronous owner callback: nonzero only if the real owner accepted the
// operation. Verify window, node, binding, kind and resource against accepted
// current state. Provider checks incarnation and enabled/modal before calling.
typedef int (*CjguiLinuxAtspiDispatch)(void *context, const CjguiLinuxAtspiCommand *command);

typedef struct CjguiLinuxAtspiPollFd {
    int fd;
    int readable;
    int writable;
} CjguiLinuxAtspiPollFd;

CjguiLinuxAtspi *cjgui_linux_atspi_create(CjguiLinuxAtspiDispatch dispatch, void *context);
// Atomic replace of one window's accepted projection; strings are copied. An
// invalid/failed publish retires that window to avoid stale writable objects.
int cjgui_linux_atspi_publish(CjguiLinuxAtspi *provider, const CjguiLinuxAtspiWindow *window);
void cjgui_linux_atspi_retire(CjguiLinuxAtspi *provider, uint64_t window_token);
// Performs bounded nonblocking I/O/dispatch. modal != 0 rejects mutations.
void cjgui_linux_atspi_pump(CjguiLinuxAtspi *provider, int modal);
// Emit the AT-SPI Window activate/deactivate event for a published window.
// Screen readers follow window activation; X11 focus in/out is the platform
// fact, and the toolkit owns this notification.
void cjgui_linux_atspi_notify_window_active(CjguiLinuxAtspi *provider, uint64_t window_token, int active);

// After each pump, return up to two current FDs and the next relative timeout
// in milliseconds; -1 means none. Polling/clock scheduling stays with owner.
size_t cjgui_linux_atspi_poll_info(CjguiLinuxAtspi *provider, CjguiLinuxAtspiPollFd *fds, size_t capacity,
                                   int *timeout_ms);
void cjgui_linux_atspi_destroy(CjguiLinuxAtspi *provider);

#ifdef __cplusplus
}
#endif
#endif
