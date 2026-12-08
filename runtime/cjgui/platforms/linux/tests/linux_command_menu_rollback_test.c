// Exercise the production X11 key route across menu/scene publication and rollback.
#include "cjgui_internal_renderer.h"
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <X11/extensions/XTest.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static unsigned failures;
static void check(const char *label, int passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", label);
    if (!passed) failures++;
}

static Window find_window(Display *display, Window parent, const char *title) {
    Window root, ancestor, *children = NULL, found = None;
    unsigned count = 0;
    char *name = NULL;
    if (XFetchName(display, parent, &name) && name) {
        int equal = strcmp(name, title) == 0;
        XFree(name);
        XClassHint hint = {0};
        if (equal && XGetClassHint(display, parent, &hint)) {
            int is_client = hint.res_class && !strcmp(hint.res_class, "Cjgui");
            if (hint.res_name) XFree(hint.res_name);
            if (hint.res_class) XFree(hint.res_class);
            if (is_client) return parent;
        }
    }
    if (XQueryTree(display, parent, &root, &ancestor, &children, &count)) {
        for (unsigned i = 0; !found && i < count; i++) found = find_window(display, children[i], title);
    }
    if (children) XFree(children);
    return found;
}

static void menu(uint64_t session, uint64_t version, const char *shortcut) {
    check("configure menu", !cjgui_internal_renderer_configure_composable_command_menu(session, version, 1));
    check("declare shortcut", !cjgui_internal_renderer_set_composable_command_menu_item(
        session, 0, "probe.action", "Probe", "", shortcut, 0, 0, 1, 0, 0));
}

static CjguiInternalRendererComposableNode root_node(uint64_t version) {
    CjguiInternalRendererComposableNode node = {0};
    node.nodeId = 100;
    node.projectionVersion = version;
    node.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_VERTICAL;
    node.width = node.clipWidth = 250;
    node.height = node.clipHeight = 150;
    return node;
}

static void direct_scene(uint64_t session, uint64_t version) {
    CjguiInternalRendererComposableNode node = root_node(version);
    check("configure scene", !cjgui_internal_renderer_configure_composable_scene(session, version, 1));
    check("set node", !cjgui_internal_renderer_set_composable_scene_node(session, 0, &node, "", "", "", "", 0));
}

static void present(uint64_t session) {
    CjguiInternalRendererFrameObservation frame = {0};
    check("present", !cjgui_internal_renderer_present_composable_scene(session, &frame) && frame.frameIndex > 0);
}

static void chord(Display *display, Window window, uint64_t session, KeySym key, int expected, const char *stage) {
    Window focus;
    int revert;
    XSetInputFocus(display, window, RevertToParent, CurrentTime);
    XSync(display, False);
    XGetInputFocus(display, &focus, &revert);
    if (focus != window) {
        check("owned window has focus", 0);
        return;
    }
    KeyCode ctrl = XKeysymToKeycode(display, XK_Control_L);
    KeyCode letter = XKeysymToKeycode(display, key);
    XTestFakeKeyEvent(display, ctrl, True, 0);
    XTestFakeKeyEvent(display, letter, True, 0);
    XTestFakeKeyEvent(display, letter, False, 0);
    XTestFakeKeyEvent(display, ctrl, False, 0);
    XSync(display, False);
    const char *wire = key == XK_k ? "shortcut:control+k" : "shortcut:control+j";
    unsigned matches = 0;
    for (int i = 0; i < 60; i++) {
        usleep(5000);
        CjguiInternalRendererEvent event = {0};
        if (cjgui_internal_renderer_pump_event(session, 5, &event)) check("pump status", 0);
        if (event.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND) {
            const char *payload = cjgui_internal_renderer_form_event_text(session);
            if (payload && !strcmp(payload, wire)) matches++;
            else check("unexpected window command", 0);
        }
    }
    printf("%s %s actual=%u expected=%d\n", stage, wire, matches, expected);
    check(stage, matches == (unsigned)expected);
}

static void keys(Display *display, Window window, uint64_t session, const char *stage, int k, int j) {
    chord(display, window, session, XK_k, k, stage);
    chord(display, window, session, XK_j, j, stage);
}

int main(void) {
    Display *display = XOpenDisplay(NULL);
    if (!display) return 2;
    CjguiInternalRendererConfig config = {300, 180, .1, .1, .1, 1};
    CjguiInternalRendererStatus status;
    uint64_t session = cjgui_internal_renderer_create(&config, &status);
    if (!session || status) return 2;
    char title[80];
    snprintf(title, sizeof(title), "CJGUI menu rollback %ld", (long)getpid());
    check("title", !cjgui_internal_renderer_set_window_title(session, title));
    Window window = None;
    for (int i = 0; i < 50; i++) {
        CjguiInternalRendererEvent event = {0};
        cjgui_internal_renderer_pump_event(session, 10, &event);
        window = find_window(display, DefaultRootWindow(display), title);
        XWindowAttributes attr;
        if (window && XGetWindowAttributes(display, window, &attr) && attr.map_state == IsViewable) break;
        window = None;
    }
    if (window) {
        // Allow the window manager to finish reparenting before taking keyboard focus.
        for (int i = 0; i < 30; i++) {
            CjguiInternalRendererEvent event = {0};
            cjgui_internal_renderer_pump_event(session, 10, &event);
        }
        XSetInputFocus(display, window, RevertToParent, CurrentTime);
        XSync(display, False);
        direct_scene(session, 1);
        menu(session, 1, "shortcut:control+k");
        present(session);
        keys(display, window, session, "accepted", 1, 0);
        check("begin v2", !cjgui_internal_renderer_begin_composable_preparation(session, 200, 1, 2, 1));
        CjguiInternalRendererComposableNode node = root_node(2);
        check("prepare node", !cjgui_internal_renderer_prepare_composable_node(
            session, 200, 0, &node, NULL, "", "", "", "", "", "", "", ""));
        uint32_t ready = 0;
        check("advance", !cjgui_internal_renderer_advance_composable_preparation(session, 200, 0, &ready) && ready);
        check("configure v2", !cjgui_internal_renderer_configure_composable_scene(session, 2, 1));
        menu(session, 2, "shortcut:control+j");
        check("cancel v2", !cjgui_internal_renderer_cancel_composable_preparation(session, 200));
        present(session);
        keys(display, window, session, "cancelled", 1, 0);
        direct_scene(session, 3);
        menu(session, 3, "shortcut:control+j");
        check("discard v3", !cjgui_internal_renderer_discard_composable_scene_candidate(session));
        present(session);
        keys(display, window, session, "discarded", 1, 0);
        direct_scene(session, 4);
        menu(session, 4, "shortcut:control+j");
        present(session);
        keys(display, window, session, "replacement", 0, 1);
    } else check("find own mapped window", 0);
    check("destroy", !cjgui_internal_renderer_destroy(session));
    XCloseDisplay(display);
    printf("failures=%u\n", failures);
    return failures ? 1 : 0;
}
