/* Read the XIM selection owner or mapped system candidate windows. */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <string.h>

static int ignore_retired_window(Display *display, XErrorEvent *event) {
    (void)display;
    (void)event;
    return 0;
}

static void candidate_windows(Display *display, Window root, Window parent, const char *match, int depth) {
    Window query_root, query_parent, *children = NULL;
    unsigned count = 0;
    if (!XQueryTree(display, parent, &query_root, &query_parent, &children, &count)) return;
    for (unsigned i = 0; i < count; ++i) {
        Window window = children[i], child = None;
        XWindowAttributes attrs;
        if (!XGetWindowAttributes(display, window, &attrs) || attrs.map_state != IsViewable) continue;
        XClassHint klass = {NULL, NULL};
        char *name = NULL;
        (void)XGetClassHint(display, window, &klass);
        (void)XFetchName(display, window, &name);
        const char *class_name = klass.res_class ? klass.res_class : "";
        const char *resource = klass.res_name ? klass.res_name : "";
        int x = 0, y = 0;
        if ((strstr(class_name, match) || strstr(resource, match) || (name && strstr(name, match))) &&
            XTranslateCoordinates(display, window, root, 0, 0, &x, &y, &child)) {
            printf("WINDOW id=0x%lx x=%d y=%d w=%d h=%d override=%d class=%s\n",
                   window, x, y, attrs.width, attrs.height, attrs.override_redirect, class_name);
        }
        if (name) XFree(name);
        if (klass.res_name) XFree(klass.res_name);
        if (klass.res_class) XFree(klass.res_class);
        if (depth > 0) candidate_windows(display, root, window, match, depth - 1);
    }
    if (children) XFree(children);
}

int main(int argc, char **argv) {
    if (argc != 3 || argv[2][0] == '\0') return 64;
    Display *display = XOpenDisplay(NULL);
    if (display == NULL) return 2;
    int status = 0;
    XSetErrorHandler(ignore_retired_window);
    if (strcmp(argv[1], "owner") == 0) {
        Atom selection = XInternAtom(display, argv[2], True);
        Window owner = selection == None ? None : XGetSelectionOwner(display, selection);
        printf("OWNER 0x%lx\n", owner);
    } else if (strcmp(argv[1], "windows") == 0) {
        Window root = DefaultRootWindow(display);
        candidate_windows(display, root, root, argv[2], 3);
    } else {
        status = 64;
    }
    XCloseDisplay(display);
    return status;
}
