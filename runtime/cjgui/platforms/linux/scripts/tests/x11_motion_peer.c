// An isolated XSETTINGS manager and a window visibility test driver.
#include <X11/Xlib.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void le32(unsigned char *out, uint32_t value) {
    for (unsigned int i = 0; i < 4; i++) out[i] = (unsigned char)(value >> (i * 8));
}

static void publish(Display *display, Window manager, Atom property, uint32_t serial, int reduce) {
    static const char field[] = "Gtk/EnableAnimations";
    unsigned char data[44] = { 0 };
    data[0] = LSBFirst;
    le32(data + 4, serial);
    le32(data + 8, 1);
    data[14] = sizeof(field) - 1;
    memcpy(data + 16, field, sizeof(field) - 1);
    le32(data + 36, serial);
    le32(data + 40, reduce ? 0 : 1);
    XChangeProperty(display, manager, property, property, 8, PropModeReplace, data, sizeof(data));
    XSync(display, False);
}

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    Display *display = XOpenDisplay(NULL);
    if (!display) return 3;
    Window root = DefaultRootWindow(display);
    if (strcmp(argv[1], "settings") != 0) {
        Window window = strtoul(argv[2], NULL, 0);
        if (!window) return 2;
        if (strcmp(argv[1], "map") == 0) XMapRaised(display, window);
        else if (strcmp(argv[1], "unmap") == 0) XUnmapWindow(display, window);
        else return 2;
        XSync(display, False);
        XCloseDisplay(display);
        return 0;
    }
    char name[32];
    snprintf(name, sizeof(name), "_XSETTINGS_S%d", DefaultScreen(display));
    Atom selection = XInternAtom(display, name, False);
    Atom property = XInternAtom(display, "_XSETTINGS_SETTINGS", False);
    if (XGetSelectionOwner(display, selection) != None) {
        fputs("The test requires an isolated X display with no settings manager.\n", stderr);
        return 4;
    }
    Window manager = XCreateSimpleWindow(display, root, 0, 0, 1, 1, 0, 0, 0);
    uint32_t serial = 1;
    publish(display, manager, property, serial, strcmp(argv[2], "on") == 0);
    XSetSelectionOwner(display, selection, manager, CurrentTime);
    if (XGetSelectionOwner(display, selection) != manager) return 5;
    XEvent announcement = {0};
    announcement.xclient.type = ClientMessage;
    announcement.xclient.window = root;
    announcement.xclient.message_type = XInternAtom(display, "MANAGER", False);
    announcement.xclient.format = 32;
    announcement.xclient.data.l[1] = (long)selection;
    announcement.xclient.data.l[2] = (long)manager;
    XSendEvent(display, root, False, StructureNotifyMask, &announcement);
    XSync(display, False);
    puts("ready");
    fflush(stdout);
    char line[32];
    while (fgets(line, sizeof(line), stdin)) {
        if (strcmp(line, "quit\n") == 0) break;
        if (strcmp(line, "on\n") != 0 && strcmp(line, "off\n") != 0) return 2;
        publish(display, manager, property, ++serial, strcmp(line, "on\n") == 0);
        printf("published %u\n", serial);
        fflush(stdout);
    }
    XDestroyWindow(display, manager);
    XCloseDisplay(display);
    return 0;
}
