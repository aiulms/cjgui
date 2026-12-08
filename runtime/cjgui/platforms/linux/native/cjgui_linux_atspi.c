#define _POSIX_C_SOURCE 200809L
#include "cjgui_linux_atspi.h"
#include "cjgui_linux_atspi_text.h"
#include <dbus/dbus.h>
#include <limits.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define ROOT "/org/a11y/atspi/accessible/root"
#define NULL_PATH "/org/a11y/atspi/null"
#define CACHE "/org/a11y/atspi/cache"
#define ACC "org.a11y.atspi.Accessible"
#define APP "org.a11y.atspi.Application"
#define COMP "org.a11y.atspi.Component"
#define ACTION "org.a11y.atspi.Action"
#define CACHE_IF "org.a11y.atspi.Cache"
#define BUS_NAME "org.a11y.Bus"
#define REGISTRY "org.a11y.atspi.Registry"
#define REGISTRY_ROOT "/org/a11y/atspi/accessible/root"
#define MAX_WINDOWS 8u
#define MAX_NODES 1024u
#define MAX_NAME 4096u
#define MAX_TEXT 65536u
#define MAX_WINDOW_BYTES (4u * 1024u * 1024u)
#define MAX_OUTGOING_BYTES (1024L * 1024L)
#define BACKOFF_MS 2000
#define CALL_MS 5000

typedef struct AtNode {
    CjguiLinuxAtspiNode view;
    char *binding, *name, *text;
    char path[128];
} AtNode;
typedef struct AtWindow {
    uint64_t token, incarnation;
    char path[128];
    char *title;
    int32_t sx, sy, width, height;
    AtNode *nodes;
    uint32_t count;
    // The toolkit's window-level activation fact (AT-SPI STATE_ACTIVE).
    uint32_t active;
} AtWindow;
enum Phase { DOWN, SESSION_HELLO, ADDRESS, A11Y_HELLO, A11Y_MATCH, EMBED, READY };
struct CjguiLinuxAtspi {
    CjguiLinuxAtspiDispatch dispatch;
    void *context;
    AtWindow windows[MAX_WINDOWS];
    uint32_t count;
    DBusConnection *session, *a11y;
    DBusPendingCall *pending;
    enum Phase phase;
    int64_t deadline, retry;
    char unique[256], parent_name[256], parent_path[256];
    int32_t app_id;
    int modal;
    int registry_lost;
    int overloaded;
};

static int64_t now_ms(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) {
        return 0;
    }
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static void node_free(AtNode *node) {
    free(node->binding);
    free(node->name);
    free(node->text);
    memset(node, 0, sizeof(*node));
}
static void window_free(AtWindow *w) {
    for (uint32_t i = 0; i < w->count; ++i) {
        node_free(&w->nodes[i]);
    }
    free(w->nodes);
    free(w->title);
    memset(w, 0, sizeof(*w));
}
// Process lifetime, not provider lifetime: a destroyed and recreated bridge
// must not reuse paths if the accessibility bus also reuses unique names.
static _Atomic uint64_t global_serial = 0;
static uint64_t next_serial(CjguiLinuxAtspi *p) {
    (void)p;
    uint64_t current = atomic_load_explicit(&global_serial, memory_order_relaxed);
    while (current != UINT64_MAX) {
        if (atomic_compare_exchange_weak_explicit(&global_serial, &current, current + 1u,
                                                  memory_order_relaxed, memory_order_relaxed)) {
            return current + 1u;
        }
    }
    return 0;
}
static void node_path(AtNode *n) {
    snprintf(n->path, sizeof(n->path), "/org/a11y/atspi/accessible/n%llu",
             (unsigned long long)n->view.id.incarnation);
}
static void window_path(AtWindow *w) {
    snprintf(w->path, sizeof(w->path), "/org/a11y/atspi/accessible/w%llu",
             (unsigned long long)w->incarnation);
}
static AtWindow *window_by_token(CjguiLinuxAtspi *p, uint64_t token) {
    for (uint32_t i = 0; i < p->count; i++) {
        if (p->windows[i].token == token) {
            return &p->windows[i];
        }
    }
    return NULL;
}
static AtNode *node_by_id(AtWindow *w, uint64_t id) {
    for (uint32_t i = 0; i < w->count; i++) {
        if (w->nodes[i].view.id.node_id == id) {
            return &w->nodes[i];
        }
    }
    return NULL;
}
static const char *parent_path(AtWindow *w, AtNode *n) {
    if (!n->view.parent_node_id) {
        return w->path;
    }
    AtNode *parent = node_by_id(w, n->view.parent_node_id);
    return parent ? parent->path : w->path;
}
static int bounded_string(const char *s, size_t max) {
    return s && strnlen(s, max + 1u) <= max && dbus_validate_utf8(s, NULL);
}
static int equal_identity(AtNode *old, const CjguiLinuxAtspiNode *n) {
    const uint32_t interfaces = CJGUI_ATSPI_TEXT | CJGUI_ATSPI_EDITABLE_TEXT | CJGUI_ATSPI_ACTION;
    return old && old->view.id.node_id == n->id.node_id && old->view.id.resource_id == n->id.resource_id &&
           old->view.id.binding_generation == n->id.binding_generation &&
           old->view.id.node_kind == n->id.node_kind && old->view.role == n->role &&
           !((old->view.flags ^ n->flags) & interfaces) &&
           strcmp(old->binding, n->id.binding_key ? n->id.binding_key : "") == 0;
}
static void disconnect_bus(CjguiLinuxAtspi *p);
static int event_ready(CjguiLinuxAtspi *p) {
    if (!p->a11y || p->phase != READY) {
        return 0;
    }
    // Publishing can be called reentrantly from an owner command while the
    // connection is dispatching. Defer close/unref until dispatch returns.
    if (dbus_connection_get_outgoing_size(p->a11y) > MAX_OUTGOING_BYTES) {
        p->overloaded = 1;
        return 0;
    }
    return 1;
}
static void send_event(CjguiLinuxAtspi *p, const char *path, const char *signal, const char *detail,
                       int first, int second);
static void cache_event(CjguiLinuxAtspi *p, const char *signal, AtWindow *w, AtNode *n);
static void child_event(CjguiLinuxAtspi *p, const char *parent, const char *child, const char *operation,
                        int index);
static void string_event(CjguiLinuxAtspi *p, const char *path, const char *signal, const char *detail,
                         int first, int second, const char *value, size_t length);
static void bounds_event(CjguiLinuxAtspi *p, AtNode *n);
static void text_change_events(CjguiLinuxAtspi *p, AtNode *old, AtNode *fresh);

CjguiLinuxAtspi *cjgui_linux_atspi_create(CjguiLinuxAtspiDispatch dispatch, void *context) {
    if (!dispatch) {
        return NULL;
    }
    CjguiLinuxAtspi *p = calloc(1, sizeof(*p));
    if (p) {
        p->dispatch = dispatch;
        p->context = context;
        p->phase = DOWN;
        p->retry = 0;
    }
    return p;
}
void cjgui_linux_atspi_retire(CjguiLinuxAtspi *p, uint64_t token) {
    if (!p) {
        return;
    }
    for (uint32_t i = 0; i < p->count; i++) {
        if (p->windows[i].token == token) {
            AtWindow *w = &p->windows[i];
            for (uint32_t j = 0; j < w->count; j++) {
                cache_event(p, "RemoveAccessible", w, &w->nodes[j]);
            }
            cache_event(p, "RemoveAccessible", w, NULL);
            child_event(p, ROOT, w->path, "remove", (int)i);
            window_free(w);
            if (i + 1 < p->count) {
                memmove(w, w + 1, sizeof(*w) * (p->count - i - 1));
            }
            --p->count;
            memset(&p->windows[p->count], 0, sizeof(*w));
            return;
        }
    }
}
int cjgui_linux_atspi_publish(CjguiLinuxAtspi *p, const CjguiLinuxAtspiWindow *in) {
    if (!p || !in || !in->token) {
        return 0;
    }
    AtWindow *old = window_by_token(p, in->token);
    if (in->node_count > MAX_NODES || (in->node_count && !in->nodes) ||
        !bounded_string(in->title, MAX_NAME) || in->width < 0 || in->height < 0 ||
        (!old && p->count == MAX_WINDOWS)) {
        goto fail;
    }
    AtWindow w = {0};
    w.token = in->token;
    w.incarnation = old ? old->incarnation : next_serial(p);
    if (!w.incarnation) {
        goto fail;
    }
    window_path(&w);
    w.sx = in->screen_x;
    w.sy = in->screen_y;
    w.width = in->width;
    w.height = in->height;
    w.active = in->active;
    w.title = strdup(in->title);
    w.nodes = calloc(in->node_count ? in->node_count : 1, sizeof(*w.nodes));
    if (!w.title || !w.nodes) {
        window_free(&w);
        goto fail;
    }
    size_t total_bytes = strlen(in->title) + 1u;
    for (uint32_t i = 0; i < in->node_count; i++) {
        const CjguiLinuxAtspiNode *src = &in->nodes[i];
        AtNode *n = &w.nodes[i];
        if (!src->id.node_id || src->id.window_token != in->token || src->width < 0 || src->height < 0 ||
            ((src->flags & CJGUI_ATSPI_EDITABLE_TEXT) && !(src->flags & CJGUI_ATSPI_TEXT)) ||
            ((src->flags & CJGUI_ATSPI_EDITABLE) && !(src->flags & CJGUI_ATSPI_EDITABLE_TEXT)) ||
            !bounded_string(src->name, MAX_NAME) ||
            !bounded_string(src->id.binding_key ? src->id.binding_key : "", MAX_NAME) ||
            src->text_length > MAX_TEXT || !src->text ||
            strnlen(src->text, src->text_length + 1) != src->text_length ||
            !dbus_validate_utf8(src->text, NULL)) {
            window_free(&w);
            goto fail;
        }
        size_t node_bytes = strlen(src->name) + 1u +
                            strlen(src->id.binding_key ? src->id.binding_key : "") + 1u + src->text_length +
                            1u;
        if (node_bytes > MAX_WINDOW_BYTES - total_bytes) {
            window_free(&w);
            goto fail;
        }
        total_bytes += node_bytes;
        for (uint32_t j = 0; j < i; j++) {
            if (w.nodes[j].view.id.node_id == src->id.node_id) {
                window_free(&w);
                goto fail;
            }
        }
        n->view = *src;
        n->binding = strdup(src->id.binding_key ? src->id.binding_key : "");
        n->name = strdup(src->name);
        n->text = strdup(src->text);
        w.count = i + 1;
        if (!n->binding || !n->name || !n->text) {
            window_free(&w);
            goto fail;
        }
        n->view.id.binding_key = n->binding;
        n->view.name = n->name;
        n->view.text = n->text;
        AtNode *previous = old ? node_by_id(old, src->id.node_id) : NULL;
        n->view.id.incarnation =
            equal_identity(previous, src) ? previous->view.id.incarnation : next_serial(p);
        if (!n->view.id.incarnation) {
            window_free(&w);
            goto fail;
        }
        node_path(n);
    }
    for (uint32_t i = 0; i < w.count; i++) {
        uint64_t parent = w.nodes[i].view.parent_node_id;
        for (uint32_t depth = 0; parent; depth++) {
            AtNode *n = node_by_id(&w, parent);
            if (!n || depth >= w.count || n->view.id.node_id == w.nodes[i].view.id.node_id) {
                window_free(&w);
                goto fail;
            }
            parent = n->view.parent_node_id;
        }
    }
    if (old) {
        for (uint32_t i = 0; i < old->count; i++) {
            AtNode *n = &old->nodes[i], *fresh = node_by_id(&w, n->view.id.node_id);
            if (!fresh || fresh->view.id.incarnation != n->view.id.incarnation) {
                int index = 0;
                for (uint32_t j = 0; j < i; j++) {
                    if (old->nodes[j].view.parent_node_id == n->view.parent_node_id) {
                        ++index;
                    }
                }
                child_event(p, parent_path(old, n), n->path, "remove", index);
                cache_event(p, "RemoveAccessible", old, n);
            }
        }
        for (uint32_t i = 0; i < w.count; i++) {
            AtNode *n = &w.nodes[i], *prev = node_by_id(old, n->view.id.node_id);
            if (!prev || prev->view.id.incarnation != n->view.id.incarnation) {
                int index = 0;
                for (uint32_t j = 0; j < i; j++) {
                    if (w.nodes[j].view.parent_node_id == n->view.parent_node_id) {
                        ++index;
                    }
                }
                cache_event(p, "AddAccessible", &w, n);
                child_event(p, parent_path(&w, n), n->path, "add", index);
                continue;
            }
            int before = 0, after = 0;
            for (uint32_t j = 0; j < old->count && &old->nodes[j] != prev; j++) {
                if (old->nodes[j].view.parent_node_id == prev->view.parent_node_id) {
                    ++before;
                }
            }
            for (uint32_t j = 0; j < i; j++) {
                if (w.nodes[j].view.parent_node_id == n->view.parent_node_id) {
                    ++after;
                }
            }
            if (strcmp(parent_path(old, prev), parent_path(&w, n)) != 0 || before != after) {
                child_event(p, parent_path(old, prev), prev->path, "remove", before);
                child_event(p, parent_path(&w, n), n->path, "add", after);
            }
            if (strcmp(n->name, prev->name)) {
                string_event(p, n->path, "PropertyChange", "accessible-name", 0, 0, n->name,
                             strlen(n->name));
            }
            if (n->view.screen_x != prev->view.screen_x || n->view.screen_y != prev->view.screen_y ||
                n->view.width != prev->view.width || n->view.height != prev->view.height) {
                bounds_event(p, n);
            }
            if (n->view.flags != prev->view.flags) {
                struct {
                    uint32_t flag;
                    const char *name;
                } states[] = {{CJGUI_ATSPI_ENABLED, "enabled"},     {CJGUI_ATSPI_ENABLED, "sensitive"},
                              {CJGUI_ATSPI_FOCUSABLE, "focusable"}, {CJGUI_ATSPI_FOCUSED, "focused"},
                              {CJGUI_ATSPI_CHECKABLE, "checkable"}, {CJGUI_ATSPI_CHECKED, "checked"},
                              {CJGUI_ATSPI_SELECTED, "selected"},   {CJGUI_ATSPI_EDITABLE, "editable"},
                              {CJGUI_ATSPI_SHOWING, "showing"},     {CJGUI_ATSPI_VISIBLE, "visible"}};
                for (size_t j = 0; j < sizeof(states) / sizeof(states[0]); j++) {
                    if ((n->view.flags ^ prev->view.flags) & states[j].flag) {
                        send_event(p, n->path, "StateChanged", states[j].name,
                                   (n->view.flags & states[j].flag) != 0, 0);
                    }
                }
            }
            const int text_changed = strcmp(n->text, prev->text) != 0;
            if (text_changed) {
                text_change_events(p, prev, n);
            }
            if (text_changed || n->view.anchor_utf16 != prev->view.anchor_utf16 ||
                n->view.caret_utf16 != prev->view.caret_utf16) {
                int32_t previous_start, previous_end, current_start, current_end;
                cjgui_linux_atspi_text_selection_range(prev->text, prev->view.text_length,
                    prev->view.anchor_utf16, prev->view.caret_utf16, &previous_start, &previous_end);
                cjgui_linux_atspi_text_selection_range(n->text, n->view.text_length,
                    n->view.anchor_utf16, n->view.caret_utf16, &current_start, &current_end);
                if (previous_start != current_start || previous_end != current_end) {
                    send_event(p, n->path, "TextSelectionChanged", "", 0, 0);
                }
            }
            if (n->view.caret_utf16 != prev->view.caret_utf16) {
                int32_t scalar =
                    cjgui_linux_atspi_text_scalar_offset(n->text, n->view.text_length, n->view.caret_utf16);
                if (scalar >= 0) {
                    send_event(p, n->path, "TextCaretMoved", "", scalar, 0);
                }
            }
        }
        window_free(old);
        *old = w;
    } else {
        p->windows[p->count++] = w;
        child_event(p, ROOT, p->windows[p->count - 1].path, "add", (int)p->count - 1);
        cache_event(p, "AddAccessible", &p->windows[p->count - 1], NULL);
        for (uint32_t i = 0; i < w.count; i++) {
            cache_event(p, "AddAccessible", &p->windows[p->count - 1], &p->windows[p->count - 1].nodes[i]);
        }
    }
    return 1;
fail:
    cjgui_linux_atspi_retire(p, in->token);
    return 0;
}

typedef struct AtObject {
    AtWindow *w;
    AtNode *n;
    int root;
} AtObject;
static int lookup(CjguiLinuxAtspi *p, const char *path, AtObject *o) {
    memset(o, 0, sizeof(*o));
    if (!strcmp(path, ROOT)) {
        o->root = 1;
        return 1;
    }
    for (uint32_t i = 0; i < p->count; i++) {
        AtWindow *w = &p->windows[i];
        if (!strcmp(path, w->path)) {
            o->w = w;
            return 1;
        }
        for (uint32_t j = 0; j < w->count; j++) {
            if (!strcmp(path, w->nodes[j].path)) {
                o->w = w;
                o->n = &w->nodes[j];
                return 1;
            }
        }
    }
    return 0;
}
static const char *object_path(AtObject o) {
    return o.root ? ROOT : (o.n ? o.n->path : o.w->path);
}
static const char *name_of(AtObject o) {
    return o.root ? "CJGUI" : (o.n ? o.n->name : o.w->title);
}
static uint32_t role_of(AtObject o) {
    return o.root ? 75u : (o.n ? o.n->view.role : 23u);
}
static const char *role_name(uint32_t role) {
    switch (role) {
    case 7:
        return "check box";
    case 23:
        return "frame";
    case 29:
        return "label";
    case 37:
        return "page tab";
    case 39:
        return "panel";
    case 43:
        return "button";
    case 49:
        return "scroll pane";
    case 61:
        return "text";
    case 62:
        return "toggle button";
    case 75:
        return "application";
    case 79:
        return "entry";
    default:
        return "unknown";
    }
}
static uint32_t child_count(CjguiLinuxAtspi *p, AtObject o) {
    if (o.root) {
        return p->count;
    }
    uint32_t count = 0;
    uint64_t id = o.n ? o.n->view.id.node_id : 0;
    for (uint32_t i = 0; i < o.w->count; i++) {
        if (o.w->nodes[i].view.parent_node_id == id) {
            ++count;
        }
    }
    return count;
}
static AtObject child_at(CjguiLinuxAtspi *p, AtObject o, uint32_t index) {
    AtObject result = {0};
    if (o.root) {
        if (index < p->count) {
            result.w = &p->windows[index];
        }
        return result;
    }
    uint64_t id = o.n ? o.n->view.id.node_id : 0;
    for (uint32_t i = 0; i < o.w->count; i++) {
        if (o.w->nodes[i].view.parent_node_id == id) {
            if (index-- == 0) {
                result.w = o.w;
                result.n = &o.w->nodes[i];
                return result;
            }
        }
    }
    return result;
}
static int index_in_parent(CjguiLinuxAtspi *p, AtObject o) {
    if (o.root) {
        return -1;
    }
    if (!o.n) {
        for (uint32_t i = 0; i < p->count; i++) {
            if (&p->windows[i] == o.w) {
                return (int)i;
            }
        }
        return -1;
    }
    int index = 0;
    for (uint32_t i = 0; i < o.w->count; i++) {
        AtNode *n = &o.w->nodes[i];
        if (n->view.parent_node_id == o.n->view.parent_node_id) {
            if (n == o.n) {
                return index;
            }
            index++;
        }
    }
    return -1;
}
static const char *parent_of(CjguiLinuxAtspi *p, AtObject o, const char **bus_name) {
    *bus_name = p->unique;
    if (o.root) {
        if (p->parent_path[0]) {
            *bus_name = p->parent_name;
            return p->parent_path;
        }
        *bus_name = "";
        return NULL_PATH;
    }
    if (!o.n) {
        return ROOT;
    }
    return parent_path(o.w, o.n);
}
static int append_ref(DBusMessageIter *iter, const char *name, const char *path) {
    DBusMessageIter st;
    return dbus_message_iter_open_container(iter, DBUS_TYPE_STRUCT, NULL, &st) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &name) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_OBJECT_PATH, &path) &&
           dbus_message_iter_close_container(iter, &st);
}
static uint32_t state_bits(AtObject o, unsigned word) {
    uint64_t bits = 0;
    uint32_t flags =
        o.n ? o.n->view.flags : (CJGUI_ATSPI_ENABLED | CJGUI_ATSPI_VISIBLE | CJGUI_ATSPI_SHOWING);
    int window_active = !o.n && o.w && o.w->active;
#define ST(flag, num)                                                                                      \
    if (flags & (flag))                                                                                    \
    bits |= (UINT64_C(1) << (num))
    ST(CJGUI_ATSPI_CHECKED, 4);
    ST(CJGUI_ATSPI_EDITABLE, 7);
    ST(CJGUI_ATSPI_ENABLED, 8);
    ST(CJGUI_ATSPI_FOCUSABLE, 11);
    ST(CJGUI_ATSPI_FOCUSED, 12);
    ST(CJGUI_ATSPI_SELECTED, 23);
    ST(CJGUI_ATSPI_ENABLED, 24);
    ST(CJGUI_ATSPI_SHOWING, 25);
    ST(CJGUI_ATSPI_VISIBLE, 30);
    ST(CJGUI_ATSPI_CHECKABLE, 41);
#undef ST
    // A screen reader picks the active frame from this bit; without it the
    // window is never considered current and focus announcements are dropped.
    if (window_active) bits |= (UINT64_C(1) << 1);
    return (uint32_t)(bits >> (word * 32));
}
static int append_states(DBusMessageIter *it, AtObject o) {
    DBusMessageIter arr;
    uint32_t a = state_bits(o, 0), b = state_bits(o, 1);
    return dbus_message_iter_open_container(it, DBUS_TYPE_ARRAY, "u", &arr) &&
           dbus_message_iter_append_basic(&arr, DBUS_TYPE_UINT32, &a) &&
           dbus_message_iter_append_basic(&arr, DBUS_TYPE_UINT32, &b) &&
           dbus_message_iter_close_container(it, &arr);
}
static int append_interfaces(DBusMessageIter *it, AtObject o) {
    DBusMessageIter arr;
    const char *base = ACC, *app = APP, *component = COMP, *action = ACTION;
    const char *text = "org.a11y.atspi.Text", *editable = "org.a11y.atspi.EditableText";
    if (!dbus_message_iter_open_container(it, DBUS_TYPE_ARRAY, "s", &arr) ||
        !dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &base)) {
        return 0;
    }
    if (o.root) {
        if (!dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &app)) {
            return 0;
        }
    } else if (!dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &component)) {
        return 0;
    }
    if (o.n && (o.n->view.flags & CJGUI_ATSPI_ACTION) &&
        !dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &action)) {
        return 0;
    }
    if (o.n && (o.n->view.flags & CJGUI_ATSPI_TEXT) &&
        !dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &text)) {
        return 0;
    }
    if (o.n && (o.n->view.flags & CJGUI_ATSPI_EDITABLE_TEXT) &&
        !dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &editable)) {
        return 0;
    }
    return dbus_message_iter_close_container(it, &arr);
}
static int append_cache_item(DBusMessageIter *array, CjguiLinuxAtspi *p, AtObject o) {
    DBusMessageIter st;
    if (!dbus_message_iter_open_container(array, DBUS_TYPE_STRUCT, NULL, &st)) {
        return 0;
    }
    const char *parent_name = NULL, *parent = parent_of(p, o, &parent_name), *empty = "",
               *name = name_of(o);
    int32_t index = index_in_parent(p, o), children = (int32_t)child_count(p, o);
    uint32_t role = role_of(o);
    return append_ref(&st, p->unique, object_path(o)) && append_ref(&st, p->unique, ROOT) &&
           append_ref(&st, parent_name, parent) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &index) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &children) && append_interfaces(&st, o) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &name) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_UINT32, &role) &&
           dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &empty) && append_states(&st, o) &&
           dbus_message_iter_close_container(array, &st);
}
static void cache_event(CjguiLinuxAtspi *p, const char *signal, AtWindow *w, AtNode *n) {
    if (!event_ready(p)) {
        return;
    }
    DBusMessage *m = dbus_message_new_signal(CACHE, CACHE_IF, signal);
    if (!m) {
        return;
    }
    DBusMessageIter root;
    dbus_message_iter_init_append(m, &root);
    AtObject o = {w, n, 0};
    int ok;
    if (!strcmp(signal, "RemoveAccessible")) {
        ok = append_ref(&root, p->unique, object_path(o));
    } else {
        DBusMessageIter arr; /* append_cache_item expects an array parent, but
                                its struct can also be appended directly. */
        (void)arr;
        ok = append_cache_item(&root, p, o);
    }
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
}
static void send_event(CjguiLinuxAtspi *p, const char *path, const char *signal, const char *detail,
                       int first, int second) {
    if (!event_ready(p)) {
        return;
    }
    DBusMessage *m = dbus_message_new_signal(path, "org.a11y.atspi.Event.Object", signal);
    if (!m) {
        return;
    }
    DBusMessageIter root, var, dict;
    dbus_message_iter_init_append(m, &root);
    int32_t a = first, b = second;
    uint32_t zero = 0;
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &detail) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &a) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &b) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "u", &var) &&
             dbus_message_iter_append_basic(&var, DBUS_TYPE_UINT32, &zero) &&
             dbus_message_iter_close_container(&root, &var) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &dict) &&
             dbus_message_iter_close_container(&root, &dict);
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
}
// AT-SPI window activation. A screen reader attaches its active frame on this
// signal; without it the client stays invisible to Orca even when the tree and
// focus events are correct. The payload mirrors the Object events above:
// detail string, two int32, an empty variant and an empty property map.
void cjgui_linux_atspi_notify_window_active(CjguiLinuxAtspi *p, uint64_t window_token, int active) {
    if (!p || !window_token || !event_ready(p)) {
        return;
    }
    AtWindow *w = window_by_token(p, window_token);
    if (!w || !w->path[0]) {
        return;
    }
    const uint32_t next = active ? 1u : 0u;
    if (w->active != next) {
        w->active = next;
        send_event(p, w->path, "StateChanged", "active", active ? 1 : 0, 0);
    }
    DBusMessage *m = dbus_message_new_signal(w->path, "org.a11y.atspi.Event.Window",
                                             active ? "activate" : "deactivate");
    if (!m) {
        return;
    }
    DBusMessageIter root, var, dict;
    dbus_message_iter_init_append(m, &root);
    const char *detail = "";
    int32_t a = 0, b = 0;
    uint32_t zero = 0;
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &detail) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &a) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &b) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "u", &var) &&
             dbus_message_iter_append_basic(&var, DBUS_TYPE_UINT32, &zero) &&
             dbus_message_iter_close_container(&root, &var) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &dict) &&
             dbus_message_iter_close_container(&root, &dict);
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
}

static void child_event(CjguiLinuxAtspi *p, const char *parent, const char *child, const char *operation,
                        int index) {
    if (!event_ready(p)) {
        return;
    }
    DBusMessage *m = dbus_message_new_signal(parent, "org.a11y.atspi.Event.Object", "ChildrenChanged");
    if (!m) {
        return;
    }
    DBusMessageIter root, var, dict;
    dbus_message_iter_init_append(m, &root);
    int32_t a = index, b = 0;
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &operation) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &a) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &b) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "(so)", &var) &&
             append_ref(&var, p->unique, child) && dbus_message_iter_close_container(&root, &var) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &dict) &&
             dbus_message_iter_close_container(&root, &dict);
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
}
static void string_event(CjguiLinuxAtspi *p, const char *path, const char *signal, const char *detail,
                         int first, int second, const char *value, size_t length) {
    if (!event_ready(p)) {
        return;
    }
    char *copy = malloc(length + 1);
    if (!copy) {
        return;
    }
    memcpy(copy, value, length);
    copy[length] = 0;
    DBusMessage *m = dbus_message_new_signal(path, "org.a11y.atspi.Event.Object", signal);
    if (!m) {
        free(copy);
        return;
    }
    DBusMessageIter root, var, dict;
    dbus_message_iter_init_append(m, &root);
    int32_t a = first, b = second;
    const char *payload = copy;
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &detail) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &a) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &b) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "s", &var) &&
             dbus_message_iter_append_basic(&var, DBUS_TYPE_STRING, &payload) &&
             dbus_message_iter_close_container(&root, &var) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &dict) &&
             dbus_message_iter_close_container(&root, &dict);
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
    free(copy);
}
static void bounds_event(CjguiLinuxAtspi *p, AtNode *n) {
    if (!event_ready(p)) {
        return;
    }
    DBusMessage *m = dbus_message_new_signal(n->path, "org.a11y.atspi.Event.Object", "BoundsChanged");
    if (!m) {
        return;
    }
    DBusMessageIter root, var, st, dict;
    dbus_message_iter_init_append(m, &root);
    const char *detail = "";
    int32_t zero = 0;
    int32_t x = n->view.screen_x, y = n->view.screen_y, w = n->view.width, h = n->view.height;
    int ok = dbus_message_iter_append_basic(&root, DBUS_TYPE_STRING, &detail) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &zero) &&
             dbus_message_iter_append_basic(&root, DBUS_TYPE_INT32, &zero) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "(iiii)", &var) &&
             dbus_message_iter_open_container(&var, DBUS_TYPE_STRUCT, NULL, &st) &&
             dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &x) &&
             dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &y) &&
             dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &w) &&
             dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &h) &&
             dbus_message_iter_close_container(&var, &st) &&
             dbus_message_iter_close_container(&root, &var) &&
             dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &dict) &&
             dbus_message_iter_close_container(&root, &dict);
    if (ok) {
        dbus_connection_send(p->a11y, m, NULL);
    }
    dbus_message_unref(m);
}
static size_t utf8_next(const char *s, size_t i, size_t length) {
    if (i >= length) {
        return length;
    }
    unsigned char c = (unsigned char)s[i];
    size_t step = c < 0x80 ? 1 : (c < 0xe0 ? 2 : (c < 0xf0 ? 3 : 4));
    return i + step <= length ? i + step : length;
}
static size_t utf8_prev(const char *s, size_t i) {
    if (!i) {
        return 0;
    }
    i--;
    while (i && ((unsigned char)s[i] & 0xc0) == 0x80) {
        i--;
    }
    return i;
}
static int32_t utf8_count(const char *s, size_t start, size_t end) {
    int32_t count = 0;
    while (start < end) {
        start = utf8_next(s, start, end);
        count++;
    }
    return count;
}
static void text_change_events(CjguiLinuxAtspi *p, AtNode *old, AtNode *fresh) {
    const char *a = old->text, *b = fresh->text;
    size_t al = old->view.text_length, bl = fresh->view.text_length;
    size_t ai = 0, bi = 0;
    int32_t prefix = 0;
    while (ai < al && bi < bl) {
        size_t an = utf8_next(a, ai, al), bn = utf8_next(b, bi, bl);
        if (an - ai != bn - bi || memcmp(a + ai, b + bi, an - ai)) {
            break;
        }
        ai = an;
        bi = bn;
        prefix++;
    }
    size_t ae = al, be = bl;
    while (ae > ai && be > bi) {
        size_t ap = utf8_prev(a, ae), bp = utf8_prev(b, be);
        if (ae - ap != be - bp || memcmp(a + ap, b + bp, ae - ap)) {
            break;
        }
        ae = ap;
        be = bp;
    }
    if (ae > ai) {
        string_event(p, fresh->path, "TextChanged", "delete", prefix, utf8_count(a, ai, ae), a + ai,
                     ae - ai);
    }
    if (be > bi) {
        string_event(p, fresh->path, "TextChanged", "insert", prefix, utf8_count(b, bi, be), b + bi,
                     be - bi);
    }
}
static DBusMessage *reply_basic(DBusMessage *call, int type, const void *value) {
    DBusMessage *r = dbus_message_new_method_return(call);
    if (r && !dbus_message_append_args(r, type, value, DBUS_TYPE_INVALID)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}
static DBusMessage *reply_ref(DBusMessage *call, const char *name, const char *path) {
    DBusMessage *r = dbus_message_new_method_return(call);
    if (!r) {
        return NULL;
    }
    DBusMessageIter it;
    dbus_message_iter_init_append(r, &it);
    if (!append_ref(&it, name, path)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}
static DBusMessage *error_reply(DBusMessage *m, const char *name, const char *detail) {
    return dbus_message_new_error(m, name, detail);
}
static DBusMessage *variant_basic(DBusMessage *m, int type, const void *value) {
    DBusMessage *r = dbus_message_new_method_return(m);
    if (!r) {
        return NULL;
    }
    DBusMessageIter root, var;
    dbus_message_iter_init_append(r, &root);
    const char sig[] = {(char)type, 0};
    if (!dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, sig, &var) ||
        !dbus_message_iter_append_basic(&var, type, value) ||
        !dbus_message_iter_close_container(&root, &var)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}
static DBusMessage *variant_ref(DBusMessage *m, const char *name, const char *path) {
    DBusMessage *r = dbus_message_new_method_return(m);
    if (!r) {
        return NULL;
    }
    DBusMessageIter root, var;
    dbus_message_iter_init_append(r, &root);
    if (!dbus_message_iter_open_container(&root, DBUS_TYPE_VARIANT, "(so)", &var) ||
        !append_ref(&var, name, path) || !dbus_message_iter_close_container(&root, &var)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}
static int dict_basic(DBusMessageIter *array, const char *key, int type, const void *value) {
    DBusMessageIter entry, var;
    const char sig[] = {(char)type, 0};
    return dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, &entry) &&
           dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key) &&
           dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, sig, &var) &&
           dbus_message_iter_append_basic(&var, type, value) &&
           dbus_message_iter_close_container(&entry, &var) &&
           dbus_message_iter_close_container(array, &entry);
}
static int dict_ref(DBusMessageIter *array, const char *key, const char *name, const char *path) {
    DBusMessageIter entry, var;
    return dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, &entry) &&
           dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key) &&
           dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "(so)", &var) &&
           append_ref(&var, name, path) && dbus_message_iter_close_container(&entry, &var) &&
           dbus_message_iter_close_container(array, &entry);
}
static DBusMessage *properties_all(CjguiLinuxAtspi *p, DBusMessage *m, AtObject o, const char *iface) {
    DBusMessage *r = dbus_message_new_method_return(m);
    if (!r) {
        return NULL;
    }
    DBusMessageIter root, array;
    dbus_message_iter_init_append(r, &root);
    if (!dbus_message_iter_open_container(&root, DBUS_TYPE_ARRAY, "{sv}", &array)) {
        dbus_message_unref(r);
        return NULL;
    }
    uint32_t version = 1;
    const char *empty = "", *name = name_of(o), *parent_name = NULL,
               *parent = parent_of(p, o, &parent_name);
    int ok = 1;
    if (!strcmp(iface, ACC)) {
        int32_t count = (int32_t)child_count(p, o);
        ok = dict_basic(&array, "Name", DBUS_TYPE_STRING, &name) &&
             dict_basic(&array, "Description", DBUS_TYPE_STRING, &empty) &&
             dict_basic(&array, "Locale", DBUS_TYPE_STRING, &empty) &&
             dict_basic(&array, "AccessibleId", DBUS_TYPE_STRING, &empty) &&
             dict_basic(&array, "HelpText", DBUS_TYPE_STRING, &empty) &&
             dict_ref(&array, "Parent", parent_name, parent) &&
             dict_basic(&array, "ChildCount", DBUS_TYPE_INT32, &count) &&
             dict_basic(&array, "version", DBUS_TYPE_UINT32, &version);
    } else if (o.root && !strcmp(iface, APP)) {
        const char *toolkit = "CJGUI", *v = "1", *atspi = "2.1";
        ok = dict_basic(&array, "Id", DBUS_TYPE_INT32, &p->app_id) &&
             dict_basic(&array, "ToolkitName", DBUS_TYPE_STRING, &toolkit) &&
             dict_basic(&array, "Version", DBUS_TYPE_STRING, &v) &&
             dict_basic(&array, "ToolkitVersion", DBUS_TYPE_STRING, &v) &&
             dict_basic(&array, "AtspiVersion", DBUS_TYPE_STRING, &atspi) &&
             dict_basic(&array, "InterfaceVersion", DBUS_TYPE_UINT32, &version);
    } else if (!o.root && !strcmp(iface, COMP)) {
        ok = dict_basic(&array, "version", DBUS_TYPE_UINT32, &version);
    } else if (o.n && (o.n->view.flags & CJGUI_ATSPI_ACTION) && !strcmp(iface, ACTION)) {
        int32_t count = 1;
        ok = dict_basic(&array, "version", DBUS_TYPE_UINT32, &version) &&
             dict_basic(&array, "NActions", DBUS_TYPE_INT32, &count);
    } else {
        dbus_message_unref(r);
        return NULL;
    }
    if (!ok || !dbus_message_iter_close_container(&root, &array)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}
static DBusMessage *properties(CjguiLinuxAtspi *p, DBusMessage *m, AtObject o) {
    const char *iface = NULL, *prop = NULL;
    if (dbus_message_is_method_call(m, DBUS_INTERFACE_PROPERTIES, "GetAll")) {
        if (!dbus_message_get_args(m, NULL, DBUS_TYPE_STRING, &iface, DBUS_TYPE_INVALID)) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid interface");
        }
        return properties_all(p, m, o, iface);
    }
    if (dbus_message_is_method_call(m, DBUS_INTERFACE_PROPERTIES, "Set")) {
        DBusMessageIter it, v;
        if (!o.root || !dbus_message_has_signature(m, "ssv") || !dbus_message_iter_init(m, &it)) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid property");
        }
        dbus_message_iter_get_basic(&it, &iface);
        dbus_message_iter_next(&it);
        dbus_message_iter_get_basic(&it, &prop);
        dbus_message_iter_next(&it);
        dbus_message_iter_recurse(&it, &v);
        if (strcmp(iface, APP) || strcmp(prop, "Id") ||
            dbus_message_iter_get_arg_type(&v) != DBUS_TYPE_INT32) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid property");
        }
        dbus_message_iter_get_basic(&v, &p->app_id);
        return dbus_message_new_method_return(m);
    }
    if (!dbus_message_is_method_call(m, DBUS_INTERFACE_PROPERTIES, "Get") ||
        !dbus_message_get_args(m, NULL, DBUS_TYPE_STRING, &iface, DBUS_TYPE_STRING, &prop,
                               DBUS_TYPE_INVALID)) {
        return NULL;
    }
    uint32_t version = 1;
    const char *empty = "";
    if (!strcmp(iface, ACC)) {
        if (!strcmp(prop, "Name")) {
            const char *n = name_of(o);
            return variant_basic(m, DBUS_TYPE_STRING, &n);
        }
        if (!strcmp(prop, "Description") || !strcmp(prop, "Locale") || !strcmp(prop, "AccessibleId") ||
            !strcmp(prop, "HelpText")) {
            return variant_basic(m, DBUS_TYPE_STRING, &empty);
        }
        if (!strcmp(prop, "ChildCount")) {
            int32_t n = (int32_t)child_count(p, o);
            return variant_basic(m, DBUS_TYPE_INT32, &n);
        }
        if (!strcmp(prop, "Parent")) {
            const char *name = NULL, *path = parent_of(p, o, &name);
            return variant_ref(m, name, path);
        }
        if (!strcmp(prop, "version")) {
            return variant_basic(m, DBUS_TYPE_UINT32, &version);
        }
    }
    if (o.root && !strcmp(iface, APP)) {
        const char *name = "CJGUI", *v = "1", *atspi = "2.1";
        if (!strcmp(prop, "Id")) {
            return variant_basic(m, DBUS_TYPE_INT32, &p->app_id);
        }
        if (!strcmp(prop, "ToolkitName")) {
            return variant_basic(m, DBUS_TYPE_STRING, &name);
        }
        if (!strcmp(prop, "Version") || !strcmp(prop, "ToolkitVersion")) {
            return variant_basic(m, DBUS_TYPE_STRING, &v);
        }
        if (!strcmp(prop, "AtspiVersion")) {
            return variant_basic(m, DBUS_TYPE_STRING, &atspi);
        }
        if (!strcmp(prop, "InterfaceVersion")) {
            return variant_basic(m, DBUS_TYPE_UINT32, &version);
        }
    }
    if (!strcmp(iface, COMP) && !o.root && !strcmp(prop, "version")) {
        return variant_basic(m, DBUS_TYPE_UINT32, &version);
    }
    if (!strcmp(iface, ACTION) && o.n && (o.n->view.flags & CJGUI_ATSPI_ACTION)) {
        if (!strcmp(prop, "NActions")) {
            int32_t n = 1;
            return variant_basic(m, DBUS_TYPE_INT32, &n);
        }
        if (!strcmp(prop, "version")) {
            return variant_basic(m, DBUS_TYPE_UINT32, &version);
        }
    }
    return NULL;
}

static int owner_command(CjguiLinuxAtspi *p, AtNode *n, CjguiLinuxAtspiCommandKind kind, uint32_t start,
                         uint32_t end, const char *value, size_t length) {
    if (!n || p->modal || !(n->view.flags & CJGUI_ATSPI_ENABLED)) {
        return 0;
    }
    CjguiLinuxAtspiCommand cmd = {0};
    cmd.id = n->view.id;
    cmd.kind = kind;
    cmd.start_utf16 = start;
    cmd.end_utf16 = end;
    cmd.replacement = value;
    cmd.replacement_length = length;
    // Callback may publish and invalidate n; do not dereference it afterwards.
    return p->dispatch(p->context, &cmd) != 0;
}
static DBusMessage *accessible(CjguiLinuxAtspi *p, DBusMessage *m, AtObject o) {
    const char *method = dbus_message_get_member(m);
    if (!method) {
        return NULL;
    }
    if (!strcmp(method, "GetRole")) {
        uint32_t role = role_of(o);
        return reply_basic(m, DBUS_TYPE_UINT32, &role);
    }
    if (!strcmp(method, "GetRoleName") || !strcmp(method, "GetLocalizedRoleName")) {
        const char *s = role_name(role_of(o));
        return reply_basic(m, DBUS_TYPE_STRING, &s);
    }
    if (!strcmp(method, "GetIndexInParent")) {
        int32_t i = index_in_parent(p, o);
        return reply_basic(m, DBUS_TYPE_INT32, &i);
    }
    if (!strcmp(method, "GetApplication")) {
        return reply_ref(m, p->unique, ROOT);
    }
    if (!strcmp(method, "GetChildAtIndex")) {
        int32_t index = -1;
        if (!dbus_message_get_args(m, NULL, DBUS_TYPE_INT32, &index, DBUS_TYPE_INVALID) || index < 0) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid child");
        }
        AtObject c = child_at(p, o, (uint32_t)index);
        return c.w ? reply_ref(m, p->unique, object_path(c)) : reply_ref(m, "", NULL_PATH);
    }
    if (!strcmp(method, "GetChildren")) {
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        DBusMessageIter it, a;
        dbus_message_iter_init_append(r, &it);
        if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "(so)", &a)) {
            dbus_message_unref(r);
            return NULL;
        }
        for (uint32_t i = 0; i < child_count(p, o); i++) {
            AtObject c = child_at(p, o, i);
            if (!append_ref(&a, p->unique, object_path(c))) {
                dbus_message_unref(r);
                return NULL;
            }
        }
        if (!dbus_message_iter_close_container(&it, &a)) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    if (!strcmp(method, "GetState") || !strcmp(method, "GetInterfaces")) {
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        DBusMessageIter it;
        dbus_message_iter_init_append(r, &it);
        if ((!strcmp(method, "GetState") ? !append_states(&it, o) : !append_interfaces(&it, o))) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    if (!strcmp(method, "GetAttributes")) {
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        DBusMessageIter it, a;
        dbus_message_iter_init_append(r, &it);
        if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "{ss}", &a) ||
            !dbus_message_iter_close_container(&it, &a)) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    if (!strcmp(method, "GetRelationSet")) {
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        DBusMessageIter it, a;
        dbus_message_iter_init_append(r, &it);
        if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "(ua(so))", &a) ||
            !dbus_message_iter_close_container(&it, &a)) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    return NULL;
}
static void rect_of(AtObject o, uint32_t coord, int32_t *x, int32_t *y, int32_t *w, int32_t *h) {
    if (!o.n) {
        *x = coord == 0 ? o.w->sx : 0;
        *y = coord == 0 ? o.w->sy : 0;
        *w = o.w->width;
        *h = o.w->height;
        return;
    }
    CjguiLinuxAtspiNode *n = &o.n->view;
    *x = coord == 0 ? n->screen_x : n->window_x;
    *y = coord == 0 ? n->screen_y : n->window_y;
    *w = n->width;
    *h = n->height;
    if (coord == 2) {
        AtNode *parent = node_by_id(o.w, n->parent_node_id);
        if (parent) {
            *x -= parent->view.window_x;
            *y -= parent->view.window_y;
        }
    }
}
static DBusMessage *component(CjguiLinuxAtspi *p, DBusMessage *m, AtObject o) {
    const char *method = dbus_message_get_member(m);
    if (!method || o.root) {
        return NULL;
    }
    if (!strcmp(method, "GrabFocus")) {
        dbus_bool_t ok = o.n && (o.n->view.flags & CJGUI_ATSPI_FOCUSABLE) &&
                         owner_command(p, o.n, CJGUI_ATSPI_FOCUS, 0, 0, NULL, 0);
        return reply_basic(m, DBUS_TYPE_BOOLEAN, &ok);
    }
    if (!strcmp(method, "GetLayer")) {
        uint32_t layer = 3;
        return reply_basic(m, DBUS_TYPE_UINT32, &layer);
    }
    if (!strcmp(method, "GetMDIZOrder")) {
        int16_t order = 0;
        return reply_basic(m, DBUS_TYPE_INT16, &order);
    }
    if (!strcmp(method, "GetAlpha")) {
        double alpha = 1.0;
        return reply_basic(m, DBUS_TYPE_DOUBLE, &alpha);
    }
    if (!strcmp(method, "GetSize")) {
        int32_t w = o.n ? o.n->view.width : o.w->width, h = o.n ? o.n->view.height : o.w->height;
        DBusMessage *r = dbus_message_new_method_return(m);
        if (r &&
            !dbus_message_append_args(r, DBUS_TYPE_INT32, &w, DBUS_TYPE_INT32, &h, DBUS_TYPE_INVALID)) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    if (!strcmp(method, "GetExtents") || !strcmp(method, "GetPosition")) {
        uint32_t coord = 0;
        if (!dbus_message_get_args(m, NULL, DBUS_TYPE_UINT32, &coord, DBUS_TYPE_INVALID) || coord > 2) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid coordinates");
        }
        int32_t x, y, w, h;
        rect_of(o, coord, &x, &y, &w, &h);
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        if (!strcmp(method, "GetPosition")) {
            if (!dbus_message_append_args(r, DBUS_TYPE_INT32, &x, DBUS_TYPE_INT32, &y, DBUS_TYPE_INVALID)) {
                dbus_message_unref(r);
                return NULL;
            }
        } else {
            DBusMessageIter it, st;
            dbus_message_iter_init_append(r, &it);
            if (!dbus_message_iter_open_container(&it, DBUS_TYPE_STRUCT, NULL, &st) ||
                !dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &x) ||
                !dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &y) ||
                !dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &w) ||
                !dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &h) ||
                !dbus_message_iter_close_container(&it, &st)) {
                dbus_message_unref(r);
                return NULL;
            }
        }
        return r;
    }
    if (!strcmp(method, "GetAccessibleAtPoint")) {
        int32_t px, py;
        uint32_t coord;
        if (!dbus_message_get_args(m, NULL, DBUS_TYPE_INT32, &px, DBUS_TYPE_INT32, &py, DBUS_TYPE_UINT32,
                                   &coord, DBUS_TYPE_INVALID) ||
            coord > 2) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid coordinates");
        }
        // Convert the input point to window coordinates. For parent-relative
        // coordinates the origin is this object's immediate parent.
        int64_t wx = px, wy = py;
        if (coord == 0) {
            wx -= o.w->sx;
            wy -= o.w->sy;
        } else if (coord == 2 && o.n) {
            AtNode *parent = node_by_id(o.w, o.n->view.parent_node_id);
            if (parent) {
                wx += parent->view.window_x;
                wy += parent->view.window_y;
            }
        }
        const char *found = NULL;
        // Paint order is snapshot order; later objects are on top. Only test
        // descendants of the queried object and their already-clipped bounds.
        for (uint32_t i = 0; i < o.w->count; i++) {
            AtNode *candidate = &o.w->nodes[i];
            uint64_t ancestor = candidate->view.parent_node_id;
            if (o.n) {
                int inside = candidate == o.n;
                for (uint32_t depth = 0; !inside && ancestor && depth < o.w->count; depth++) {
                    if (ancestor == o.n->view.id.node_id) {
                        inside = 1;
                        break;
                    }
                    AtNode *parent = node_by_id(o.w, ancestor);
                    if (!parent) {
                        break;
                    }
                    ancestor = parent->view.parent_node_id;
                }
                if (!inside) {
                    continue;
                }
            }
            CjguiLinuxAtspiNode *v = &candidate->view;
            if ((v->flags & CJGUI_ATSPI_SHOWING) && wx >= v->window_x && wy >= v->window_y &&
                wx < (int64_t)v->window_x + v->width && wy < (int64_t)v->window_y + v->height) {
                found = candidate->path;
            }
        }
        return found ? reply_ref(m, p->unique, found) : reply_ref(m, "", NULL_PATH);
    }
    if (!strcmp(method, "Contains")) {
        int32_t px, py, x, y, w, h;
        uint32_t coord;
        if (!dbus_message_get_args(m, NULL, DBUS_TYPE_INT32, &px, DBUS_TYPE_INT32, &py, DBUS_TYPE_UINT32,
                                   &coord, DBUS_TYPE_INVALID) ||
            coord > 2) {
            return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid coordinates");
        }
        rect_of(o, coord, &x, &y, &w, &h);
        dbus_bool_t yes = (int64_t)px >= x && (int64_t)py >= y && (int64_t)px < (int64_t)x + w &&
                          (int64_t)py < (int64_t)y + h;
        return reply_basic(m, DBUS_TYPE_BOOLEAN, &yes);
    }
    return NULL;
}
static DBusMessage *action(CjguiLinuxAtspi *p, DBusMessage *m, AtObject o) {
    if (!o.n || !(o.n->view.flags & CJGUI_ATSPI_ACTION)) {
        return NULL;
    }
    const char *method = dbus_message_get_member(m);
    if (!method) {
        return NULL;
    }
    if (!strcmp(method, "GetActions")) {
        DBusMessage *r = dbus_message_new_method_return(m);
        if (!r) {
            return NULL;
        }
        DBusMessageIter it, a, st;
        const char *click = "click", *desc = "Activate", *empty = "";
        dbus_message_iter_init_append(r, &it);
        if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "(sss)", &a) ||
            !dbus_message_iter_open_container(&a, DBUS_TYPE_STRUCT, NULL, &st) ||
            !dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &click) ||
            !dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &desc) ||
            !dbus_message_iter_append_basic(&st, DBUS_TYPE_STRING, &empty) ||
            !dbus_message_iter_close_container(&a, &st) || !dbus_message_iter_close_container(&it, &a)) {
            dbus_message_unref(r);
            return NULL;
        }
        return r;
    }
    int32_t index;
    if (!dbus_message_get_args(m, NULL, DBUS_TYPE_INT32, &index, DBUS_TYPE_INVALID)) {
        return error_reply(m, DBUS_ERROR_INVALID_ARGS, "invalid action index");
    }
    if (!strcmp(method, "DoAction")) {
        dbus_bool_t accepted = index == 0 && owner_command(p, o.n, CJGUI_ATSPI_PRESS, 0, 0, NULL, 0);
        return reply_basic(m, DBUS_TYPE_BOOLEAN, &accepted);
    }
    const char *text = "";
    if (index == 0) {
        if (!strcmp(method, "GetName")) {
            text = "click";
        } else if (!strcmp(method, "GetLocalizedName")) {
            text = "Click";
        } else if (!strcmp(method, "GetDescription")) {
            text = "Activate";
        }
    }
    if (!strcmp(method, "GetName") || !strcmp(method, "GetLocalizedName") ||
        !strcmp(method, "GetDescription") || !strcmp(method, "GetKeyBinding")) {
        return reply_basic(m, DBUS_TYPE_STRING, &text);
    }
    return NULL;
}
static DBusMessage *cache_reply(CjguiLinuxAtspi *p, DBusMessage *m) {
    if (dbus_message_is_method_call(m, DBUS_INTERFACE_PROPERTIES, "Get")) {
        const char *iface = NULL, *prop = NULL;
        uint32_t version = 1;
        if (dbus_message_get_args(m, NULL, DBUS_TYPE_STRING, &iface, DBUS_TYPE_STRING, &prop,
                                  DBUS_TYPE_INVALID) &&
            !strcmp(iface, CACHE_IF) && !strcmp(prop, "version")) {
            return variant_basic(m, DBUS_TYPE_UINT32, &version);
        }
    }
    if (!dbus_message_is_method_call(m, CACHE_IF, "GetItems")) {
        return NULL;
    }
    DBusMessage *r = dbus_message_new_method_return(m);
    if (!r) {
        return NULL;
    }
    DBusMessageIter it, a;
    dbus_message_iter_init_append(r, &it);
    if (!dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "((so)(so)(so)iiassusau)", &a)) {
        dbus_message_unref(r);
        return NULL;
    }
    AtObject root = {0};
    root.root = 1;
    if (!append_cache_item(&a, p, root)) {
        dbus_message_unref(r);
        return NULL;
    }
    for (uint32_t i = 0; i < p->count; i++) {
        AtObject win = {&p->windows[i], NULL, 0};
        if (!append_cache_item(&a, p, win)) {
            dbus_message_unref(r);
            return NULL;
        }
        for (uint32_t j = 0; j < p->windows[i].count; j++) {
            AtObject n = {&p->windows[i], &p->windows[i].nodes[j], 0};
            if (!append_cache_item(&a, p, n)) {
                dbus_message_unref(r);
                return NULL;
            }
        }
    }
    if (!dbus_message_iter_close_container(&it, &a)) {
        dbus_message_unref(r);
        return NULL;
    }
    return r;
}

typedef struct TextContext {
    CjguiLinuxAtspi *provider;
    uint64_t window_token, node_id, incarnation;
} TextContext;
static int text_submit(void *data, CjguiLinuxAtspiTextCommand command, uint32_t start, uint32_t end,
                       const char *replacement, size_t length) {
    TextContext *ctx = data;
    AtWindow *w = window_by_token(ctx->provider, ctx->window_token);
    AtNode *n = w ? node_by_id(w, ctx->node_id) : NULL;
    if (!n || n->view.id.incarnation != ctx->incarnation || !(n->view.flags & CJGUI_ATSPI_TEXT)) {
        return 0;
    }
    if (command == CJGUI_LINUX_ATSPI_TEXT_REPLACE && !(n->view.flags & CJGUI_ATSPI_EDITABLE)) {
        return 0;
    }
    if (command != CJGUI_LINUX_ATSPI_TEXT_SET_SELECTION && command != CJGUI_LINUX_ATSPI_TEXT_REPLACE) {
        return 0;
    }
    return owner_command(ctx->provider, n,
                         command == CJGUI_LINUX_ATSPI_TEXT_REPLACE ? CJGUI_ATSPI_REPLACE
                                                                   : CJGUI_ATSPI_SET_SELECTION,
                         start, end, replacement, length);
}

static DBusMessage *introspection(DBusMessage *m, AtObject o) {
    static const char *common =
        "<node><interface name='org.a11y.atspi.Accessible'>"
        "<property name='Name' type='s' access='read'/><property name='Description' type='s' "
        "access='read'/>"
        "<property name='Parent' type='(so)' access='read'/><property name='ChildCount' type='i' "
        "access='read'/>"
        "<method name='GetChildren'><arg type='a(so)' direction='out'/></method>"
        "<method name='GetChildAtIndex'><arg type='i' direction='in'/><arg type='(so)' "
        "direction='out'/></method>"
        "<method name='GetIndexInParent'><arg type='i' direction='out'/></method>"
        "<method name='GetRole'><arg type='u' direction='out'/></method>"
        "<method name='GetRoleName'><arg type='s' direction='out'/></method>"
        "<method name='GetLocalizedRoleName'><arg type='s' direction='out'/></method>"
        "<method name='GetState'><arg type='au' direction='out'/></method>"
        "<method name='GetInterfaces'><arg type='as' direction='out'/></method>"
        "<method name='GetApplication'><arg type='(so)' direction='out'/></method>"
        "<method name='GetRelationSet'><arg type='a(ua(so))' direction='out'/></method>"
        "<method name='GetAttributes'><arg type='a{ss}' direction='out'/></method></interface>";
    static const char *app =
        "<interface name='org.a11y.atspi.Application'>"
        "<property name='Id' type='i' access='readwrite'/><property name='ToolkitName' type='s' "
        "access='read'/>"
        "<property name='ToolkitVersion' type='s' access='read'/><property name='AtspiVersion' type='s' "
        "access='read'/>"
        "<method name='GetApplicationBusAddress'><arg type='s' direction='out'/></method></interface>";
    static const char *component_xml =
        "<interface name='org.a11y.atspi.Component'>"
        "<method name='GrabFocus'><arg type='b' direction='out'/></method>"
        "<method name='GetExtents'><arg type='u' direction='in'/><arg type='(iiii)' "
        "direction='out'/></method>"
        "<method name='GetPosition'><arg type='u' direction='in'/><arg type='i' direction='out'/><arg "
        "type='i' direction='out'/></method>"
        "<method name='GetSize'><arg type='i' direction='out'/><arg type='i' direction='out'/></method>"
        "<method name='Contains'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg type='u' "
        "direction='in'/><arg type='b' direction='out'/></method>"
        "<method name='GetAccessibleAtPoint'><arg type='i' direction='in'/><arg type='i' "
        "direction='in'/><arg type='u' direction='in'/><arg type='(so)' "
        "direction='out'/></method></interface>";
    static const char *action_xml =
        "<interface name='org.a11y.atspi.Action'><property name='NActions' type='i' access='read'/>"
        "<method name='DoAction'><arg type='i' direction='in'/><arg type='b' direction='out'/></method>"
        "<method name='GetName'><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
        "<method name='GetDescription'><arg type='i' direction='in'/><arg type='s' "
        "direction='out'/></method>"
        "<method name='GetLocalizedName'><arg type='i' direction='in'/><arg type='s' "
        "direction='out'/></method>"
        "<method name='GetKeyBinding'><arg type='i' direction='in'/><arg type='s' "
        "direction='out'/></method>"
        "<method name='GetActions'><arg type='a(sss)' direction='out'/></method></interface>";
    static const char *text_xml =
        "<interface name='org.a11y.atspi.Text'>"
        "<property name='CharacterCount' type='i' access='read'/><property name='CaretOffset' type='i' "
        "access='read'/>"
        "<method name='GetText'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg type='s' "
        "direction='out'/></method>"
        "<method name='GetCharacterAtOffset'><arg type='i' direction='in'/><arg type='i' "
        "direction='out'/></method>"
        "<method name='SetCaretOffset'><arg type='i' direction='in'/><arg type='b' "
        "direction='out'/></method>"
        "<method name='GetNSelections'><arg type='i' direction='out'/></method>"
        "<method name='GetSelection'><arg type='i' direction='in'/><arg type='i' direction='out'/><arg "
        "type='i' direction='out'/></method>"
        "<method name='AddSelection'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg "
        "type='b' direction='out'/></method>"
        "<method name='SetSelection'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg "
        "type='i' direction='in'/><arg type='b' direction='out'/></method>"
        "<method name='RemoveSelection'><arg type='i' direction='in'/><arg type='b' "
        "direction='out'/></method></interface>";
    static const char *editable_xml =
        "<interface name='org.a11y.atspi.EditableText'>"
        "<method name='SetTextContents'><arg type='s' direction='in'/><arg type='b' "
        "direction='out'/></method>"
        "<method name='InsertText'><arg type='i' direction='in'/><arg type='s' direction='in'/><arg "
        "type='i' direction='in'/><arg type='b' direction='out'/></method>"
        "<method name='DeleteText'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg "
        "type='b' direction='out'/></method></interface>";
    char xml[8192];
    int n = snprintf(xml, sizeof(xml), "%s%s%s%s%s</node>", common, o.root ? app : component_xml,
                     o.n && (o.n->view.flags & CJGUI_ATSPI_ACTION) ? action_xml : "",
                     o.n && (o.n->view.flags & CJGUI_ATSPI_TEXT) ? text_xml : "",
                     o.n && (o.n->view.flags & CJGUI_ATSPI_EDITABLE_TEXT) ? editable_xml : "");
    if (n < 0 || (size_t)n >= sizeof(xml)) {
        return NULL;
    }
    const char *value = xml;
    return reply_basic(m, DBUS_TYPE_STRING, &value);
}

static DBusHandlerResult receive(DBusConnection *connection, DBusMessage *m, void *data) {
    CjguiLinuxAtspi *p = data;
    if (dbus_message_get_type(m) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    const char *path = dbus_message_get_path(m);
    if (!path) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    DBusMessage *reply = NULL;
    AtObject o;
    if (!strcmp(path, CACHE)) {
        reply = cache_reply(p, m);
    } else if (!lookup(p, path, &o)) {
        reply = error_reply(m, DBUS_ERROR_UNKNOWN_OBJECT, "retired accessible");
    } else {
        const char *iface = dbus_message_get_interface(m);
        if (dbus_message_is_method_call(m, DBUS_INTERFACE_INTROSPECTABLE, "Introspect")) {
            reply = introspection(m, o);
        }
        if (!reply && o.n && (o.n->view.flags & CJGUI_ATSPI_TEXT) &&
            (!iface || strcmp(iface, "org.a11y.atspi.EditableText") ||
             (o.n->view.flags & CJGUI_ATSPI_EDITABLE_TEXT))) {
            CjguiLinuxAtspiTextView view = {o.n->text,
                                            o.n->view.text_length,
                                            o.n->view.caret_utf16,
                                            o.n->view.anchor_utf16,
                                            !!(o.n->view.flags & CJGUI_ATSPI_ENABLED),
                                            !!(o.n->view.flags & CJGUI_ATSPI_EDITABLE)};
            TextContext ctx = {p, o.w->token, o.n->view.id.node_id, o.n->view.id.incarnation};
            reply = cjgui_linux_atspi_text_reply(m, &view, text_submit, &ctx);
        }
        if (!reply && iface && !strcmp(iface, DBUS_INTERFACE_PROPERTIES)) {
            reply = properties(p, m, o);
        } else if (!reply && iface && !strcmp(iface, ACC)) {
            reply = accessible(p, m, o);
        } else if (!reply && iface && !strcmp(iface, COMP)) {
            reply = component(p, m, o);
        } else if (!reply && iface && !strcmp(iface, ACTION)) {
            reply = action(p, m, o);
        } else if (!reply && o.root && iface && !strcmp(iface, APP) &&
                   dbus_message_is_method_call(m, APP, "GetApplicationBusAddress")) {
            const char *empty = "";
            reply = reply_basic(m, DBUS_TYPE_STRING, &empty);
        }
    }
    if (!reply) {
        reply = error_reply(m, DBUS_ERROR_UNKNOWN_METHOD, "unsupported accessibility method");
    }
    if (reply) {
        dbus_connection_send(connection, reply, NULL);
        dbus_message_unref(reply);
    }
    return DBUS_HANDLER_RESULT_HANDLED;
}
static DBusHandlerResult registry_filter(DBusConnection *connection, DBusMessage *m, void *data) {
    (void)connection;
    CjguiLinuxAtspi *p = data;
    const char *sender = dbus_message_get_sender(m);
    if (sender && !strcmp(sender, DBUS_SERVICE_DBUS) &&
        dbus_message_is_signal(m, DBUS_INTERFACE_DBUS, "NameOwnerChanged")) {
        const char *name = NULL, *old = NULL, *next = NULL;
        if (dbus_message_get_args(m, NULL, DBUS_TYPE_STRING, &name, DBUS_TYPE_STRING, &old,
                                  DBUS_TYPE_STRING, &next, DBUS_TYPE_INVALID) &&
            !strcmp(name, REGISTRY) && old[0] && strcmp(old, next)) {
            p->registry_lost = 1;
        }
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}
static DBusObjectPathVTable vtable = {NULL, receive, NULL, NULL, NULL, NULL};
static void connection_free(DBusConnection **c) {
    if (*c) {
        dbus_connection_close(*c);
        dbus_connection_unref(*c);
        *c = NULL;
    }
}
static void disconnect_bus(CjguiLinuxAtspi *p) {
    if (p->pending) {
        dbus_pending_call_cancel(p->pending);
        dbus_pending_call_unref(p->pending);
        p->pending = NULL;
    }
    connection_free(&p->session);
    connection_free(&p->a11y);
    p->unique[0] = 0;
    p->parent_name[0] = 0;
    p->parent_path[0] = 0;
    p->registry_lost = 0;
    p->overloaded = 0;
    p->phase = DOWN;
    p->retry = now_ms() + BACKOFF_MS;
}
static int queue_method(CjguiLinuxAtspi *p, DBusConnection *c, DBusMessage *m, enum Phase next) {
    if (!m) {
        return 0;
    }
    DBusPendingCall *pending = NULL;
    int ok = dbus_connection_send_with_reply(c, m, &pending, CALL_MS);
    dbus_message_unref(m);
    if (!ok || !pending) {
        return 0;
    }
    p->pending = pending;
    p->phase = next;
    p->deadline = now_ms() + CALL_MS;
    return 1;
}
static int begin_hello(CjguiLinuxAtspi *p, DBusConnection *c, enum Phase next) {
    DBusMessage *m =
        dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS, DBUS_INTERFACE_DBUS, "Hello");
    return queue_method(p, c, m, next);
}
static DBusConnection *open_connection(const char *address) {
    if (!address || !address[0]) {
        return NULL;
    }
    DBusError error;
    dbus_error_init(&error);
    DBusConnection *c = dbus_connection_open_private(address, &error);
    dbus_error_free(&error);
    if (c) {
        dbus_connection_set_exit_on_disconnect(c, FALSE);
    }
    return c;
}
static int begin_a11y(CjguiLinuxAtspi *p, const char *address) {
    p->a11y = open_connection(address);
    if (!p->a11y) {
        return 0;
    }
    if (!dbus_connection_register_fallback(p->a11y, "/org/a11y/atspi", &vtable, p) ||
        !dbus_connection_add_filter(p->a11y, registry_filter, p, NULL)) {
        return 0;
    }
    return begin_hello(p, p->a11y, A11Y_HELLO);
}
static int begin_embed(CjguiLinuxAtspi *p) {
    DBusMessage *m =
        dbus_message_new_method_call(REGISTRY, REGISTRY_ROOT, "org.a11y.atspi.Socket", "Embed");
    if (!m) {
        return 0;
    }
    DBusMessageIter it;
    dbus_message_iter_init_append(m, &it);
    if (!append_ref(&it, p->unique, ROOT)) {
        dbus_message_unref(m);
        return 0;
    }
    return queue_method(p, p->a11y, m, EMBED);
}
static int completed_stage(CjguiLinuxAtspi *p, DBusMessage *reply) {
    if (!reply || dbus_message_get_type(reply) != DBUS_MESSAGE_TYPE_METHOD_RETURN) {
        return 0;
    }
    if (p->phase == SESSION_HELLO || p->phase == A11Y_HELLO) {
        const char *unique = NULL;
        if (!dbus_message_get_args(reply, NULL, DBUS_TYPE_STRING, &unique, DBUS_TYPE_INVALID) || !unique ||
            unique[0] != ':') {
            return 0;
        }
        DBusConnection *c = p->phase == SESSION_HELLO ? p->session : p->a11y;
        if (!dbus_bus_set_unique_name(c, unique)) {
            return 0;
        }
        if (p->phase == SESSION_HELLO) {
            DBusMessage *m =
                dbus_message_new_method_call(BUS_NAME, "/org/a11y/bus", BUS_NAME, "GetAddress");
            return queue_method(p, p->session, m, ADDRESS);
        }
        if (strlen(unique) >= sizeof(p->unique)) {
            return 0;
        }
        strcpy(p->unique, unique);
        // A new bus can reuse a D-Bus unique name after restart. Rotate all
        // non-root paths as well, so stale references never target new owners.
        for (uint32_t i = 0; i < p->count; i++) {
            AtWindow *w = &p->windows[i];
            w->incarnation = next_serial(p);
            if (!w->incarnation) {
                return 0;
            }
            window_path(w);
            for (uint32_t j = 0; j < w->count; j++) {
                w->nodes[j].view.id.incarnation = next_serial(p);
                if (!w->nodes[j].view.id.incarnation) {
                    return 0;
                }
                node_path(&w->nodes[j]);
            }
        }
        DBusMessage *match = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
                                                          DBUS_INTERFACE_DBUS, "AddMatch");
        const char *rule = "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',"
                           "member='NameOwnerChanged',arg0='" REGISTRY "'";
        if (!match || !dbus_message_append_args(match, DBUS_TYPE_STRING, &rule, DBUS_TYPE_INVALID)) {
            if (match) {
                dbus_message_unref(match);
            }
            return 0;
        }
        return queue_method(p, p->a11y, match, A11Y_MATCH);
    }
    if (p->phase == A11Y_MATCH) {
        return begin_embed(p);
    }
    if (p->phase == ADDRESS) {
        const char *address = NULL;
        if (!dbus_message_get_args(reply, NULL, DBUS_TYPE_STRING, &address, DBUS_TYPE_INVALID) ||
            !address || strlen(address) > 8192) {
            return 0;
        }
        return begin_a11y(p, address);
    }
    if (p->phase == EMBED) {
        DBusMessageIter it, st;
        if (!dbus_message_has_signature(reply, "(so)") || !dbus_message_iter_init(reply, &it)) {
            return 0;
        }
        dbus_message_iter_recurse(&it, &st);
        const char *name = NULL, *path = NULL;
        dbus_message_iter_get_basic(&st, &name);
        dbus_message_iter_next(&st);
        dbus_message_iter_get_basic(&st, &path);
        if (!name || !path || strlen(name) >= sizeof(p->parent_name) ||
            strlen(path) >= sizeof(p->parent_path)) {
            return 0;
        }
        strcpy(p->parent_name, name);
        strcpy(p->parent_path, path);
        p->phase = READY;
        connection_free(&p->session);
        DBusMessage *signal = dbus_message_new_signal(CACHE, CACHE_IF, "Ready");
        if (signal) {
            dbus_connection_send(p->a11y, signal, NULL);
            dbus_message_unref(signal);
        }
        return 1;
    }
    return 0;
}
void cjgui_linux_atspi_pump(CjguiLinuxAtspi *p, int modal) {
    if (!p) {
        return;
    }
    p->modal = modal != 0;
    int64_t now = now_ms();
    if (p->phase == DOWN) {
        if (now < p->retry) {
            return;
        }
        const char *address = getenv("DBUS_SESSION_BUS_ADDRESS");
        p->session = open_connection(address);
        if (!p->session || !begin_hello(p, p->session, SESSION_HELLO)) {
            disconnect_bus(p);
            return;
        }
    }
    DBusConnection *connections[2] = {p->session, p->a11y};
    for (unsigned i = 0; i < 2; i++) {
        if (connections[i]) {
            if (!dbus_connection_read_write(connections[i], 0)) {
                disconnect_bus(p);
                return;
            }
            for (unsigned n = 0; n < 64; n++) {
                if (dbus_connection_get_outgoing_size(connections[i]) > MAX_OUTGOING_BYTES) {
                    break;
                }
                DBusDispatchStatus status = dbus_connection_dispatch(connections[i]);
                if (status != DBUS_DISPATCH_DATA_REMAINS || p->overloaded || p->registry_lost) {
                    break;
                }
            }
        }
    }
    if (p->registry_lost || p->overloaded) {
        disconnect_bus(p);
        return;
    }
    if (p->pending && dbus_pending_call_get_completed(p->pending)) {
        DBusPendingCall *pending = p->pending;
        p->pending = NULL;
        DBusMessage *reply = dbus_pending_call_steal_reply(pending);
        dbus_pending_call_unref(pending);
        int ok = completed_stage(p, reply);
        if (reply) {
            dbus_message_unref(reply);
        }
        if (!ok) {
            disconnect_bus(p);
            return;
        }
    } else if (p->pending && now_ms() >= p->deadline) {
        disconnect_bus(p);
        return;
    }
}
size_t cjgui_linux_atspi_poll_info(CjguiLinuxAtspi *p, CjguiLinuxAtspiPollFd *fds, size_t capacity,
                                   int *timeout_ms) {
    if (timeout_ms) {
        *timeout_ms = -1;
    }
    if (!p) {
        return 0;
    }
    size_t count = 0;
    DBusConnection *connections[2] = {p->session, p->a11y};
    for (unsigned i = 0; i < 2; i++) {
        if (connections[i]) {
            int fd = -1;
            if (dbus_connection_get_unix_fd(connections[i], &fd) && fd >= 0) {
                if (count < capacity && fds) {
                    fds[count].fd = fd;
                    fds[count].readable = 1;
                    fds[count].writable = dbus_connection_has_messages_to_send(connections[i]);
                }
                count++;
            }
        }
    }
    int64_t due = p->phase == DOWN ? p->retry : (p->pending ? p->deadline : -1);
    if (timeout_ms && due >= 0) {
        int64_t remain = due - now_ms();
        *timeout_ms = remain <= 0 ? 0 : (remain > INT_MAX ? INT_MAX : (int)remain);
    }
    for (unsigned i = 0; i < 2; i++) {
        if (connections[i] &&
            dbus_connection_get_dispatch_status(connections[i]) == DBUS_DISPATCH_DATA_REMAINS &&
            dbus_connection_get_outgoing_size(connections[i]) <= MAX_OUTGOING_BYTES && timeout_ms) {
            *timeout_ms = 0;
        }
    }
    return count;
}
void cjgui_linux_atspi_destroy(CjguiLinuxAtspi *p) {
    if (!p) {
        return;
    }
    disconnect_bus(p);
    for (uint32_t i = 0; i < p->count; i++) {
        window_free(&p->windows[i]);
    }
    free(p);
}
