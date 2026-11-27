#define _POSIX_C_SOURCE 200809L

#include "cjgui_linux_motion_settings.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// One process fact sequence, shared by the normal owner-thread X11 pumps.
// Every live generation observes the same current setting on its display.
static uint64_t factSequence;
static int factValue;
static int factSource = -1;
static uint64_t nextConfigReadMs;
static int configValue;

static uint32_t read_number(const unsigned char *bytes, unsigned int width, int bigEndian) {
    uint32_t result = 0;
    for (unsigned int i = 0; i < width; ++i) {
        unsigned int index = bigEndian ? i : width - 1 - i;
        result = (result << 8) | bytes[index];
    }
    return result;
}

int cjgui_linux_motion_settings_parse(const unsigned char *data, unsigned long size, int *reduce) {
    static const char name[] = "Gtk/EnableAnimations";
    if (!data || !reduce || size < 12 || (data[0] != LSBFirst && data[0] != MSBFirst)) return 0;
    int big = data[0] == MSBFirst;
    uint32_t count = read_number(data + 8, 4, big);
    unsigned long pos = 12;
    int found = 0, value = 0;
    for (uint32_t i = 0; i < count; ++i) {
        if (size - pos < 4) return 0;
        unsigned int type = data[pos];
        uint32_t nameLength = read_number(data + pos + 2, 2, big);
        pos += 4;
        unsigned long padded = ((unsigned long)nameLength + 3) & ~3ul;
        if (padded > size - pos || size - pos - padded < 4) return 0;
        int matches = nameLength == sizeof(name) - 1 && memcmp(data + pos, name, nameLength) == 0;
        pos += padded + 4;  // Skip last-change serial.
        switch (type) {
            case 0:  // Integer
                if (size - pos < 4) return 0;
                if (matches) {
                    uint32_t enabled = read_number(data + pos, 4, big);
                    if (found || enabled > 1) return 0;
                    value = enabled == 0;
                    found = 1;
                }
                pos += 4;
                break;
            case 1: {  // String
                if (size - pos < 4) return 0;
                uint32_t length = read_number(data + pos, 4, big);
                pos += 4;
                if (length > size - pos) return 0;
                padded = ((unsigned long)length + 3) & ~3ul;
                if (padded > size - pos) return 0;
                pos += padded;
                break;
            }
            case 2:  // RGBA
                if (size - pos < 8) return 0;
                pos += 8;
                break;
            default:
                return 0;
        }
    }
    if (found) *reduce = value;
    return found;
}

static void read_manager_property(CjguiLinuxMotionSettings *state, Display *display) {
    if (state->manager == None) {
        state->hasDesktopValue = 0;
        return;
    }
    Atom type = None;
    unsigned char *data = NULL;
    unsigned long size = 0, remaining = 0;
    int format = 0;
    // The full settings property is small. Reject oversized/malformed data
    // before parsing, including any truncated property read.
    if (XGetWindowProperty(display, state->manager, state->settings, 0, 16384, False,
            state->settings, &type, &format, &size, &remaining, &data) == Success &&
            type == state->settings && format == 8 && remaining == 0) {
        state->hasDesktopValue = cjgui_linux_motion_settings_parse(data, size, &state->desktopValue);
    } else if (type == None) {
        state->hasDesktopValue = 0;
    }
    if (data) XFree(data);
}

static void watch_manager(CjguiLinuxMotionSettings *state, Display *display) {
    // The selection owner can exit between query and subscription. This
    // short ICCCM manager-selection transaction subscribes to the same owner.
    XGrabServer(display);
    Window previous = state->manager;
    state->manager = XGetSelectionOwner(display, state->selection);
    if (previous != state->manager) state->hasDesktopValue = 0;
    if (previous != None && previous != state->manager) {
        XWindowAttributes attributes;
        if (XGetWindowAttributes(display, previous, &attributes)) {
            XSelectInput(display, previous, attributes.your_event_mask & ~(PropertyChangeMask | StructureNotifyMask));
        }
    }
    if (state->manager != None && previous != state->manager) {
        XSelectInput(display, state->manager, StructureNotifyMask | PropertyChangeMask);
    }
    read_manager_property(state, display);
    XUngrabServer(display);
    XFlush(display);
}

void cjgui_linux_motion_settings_start(CjguiLinuxMotionSettings *state, Display *display, int screen) {
    char name[32];
    snprintf(name, sizeof(name), "_XSETTINGS_S%d", screen);
    state->root = RootWindow(display, screen);
    state->managerMessage = XInternAtom(display, "MANAGER", False);
    state->selection = XInternAtom(display, name, False);
    state->settings = XInternAtom(display, "_XSETTINGS_SETTINGS", False);
    XWindowAttributes attributes;
    if (XGetWindowAttributes(display, state->root, &attributes)) {
        XSelectInput(display, state->root, attributes.your_event_mask | StructureNotifyMask);
    }
    watch_manager(state, display);
}

int cjgui_linux_motion_settings_event(CjguiLinuxMotionSettings *state, Display *display, const XEvent *event) {
    if (event->type == ClientMessage && event->xclient.window == state->root &&
        event->xclient.message_type == state->managerMessage && event->xclient.format == 32 &&
        (Atom)event->xclient.data.l[1] == state->selection) {
        watch_manager(state, display);
        return 1;
    }
    if (event->type == DestroyNotify && event->xdestroywindow.window == state->manager) {
        state->manager = None;
        watch_manager(state, display);
        return 1;
    }
    if (event->type == PropertyNotify && event->xproperty.window == state->manager &&
        event->xproperty.atom == state->settings) {
        // Recheck selection ownership even if the former manager is still alive.
        watch_manager(state, display);
        return 1;
    }
    return 0;
}

void cjgui_linux_motion_settings_value(const CjguiLinuxMotionSettings *state, uint64_t *seq, int32_t *reduce) {
    int value = 0;
    int source = 0;
    if (cjgui_linux_motion_override(&value)) {
        source = 2;
    } else if (state && state->hasDesktopValue) {
        source = 1;
        value = state->desktopValue;
    } else {
        struct timespec now;
        if (clock_gettime(CLOCK_MONOTONIC, &now) == 0) {
            uint64_t ms = (uint64_t)now.tv_sec * 1000u + (uint64_t)now.tv_nsec / 1000000u;
            if (ms >= nextConfigReadMs) {
                configValue = cjgui_linux_motion_configuration();
                nextConfigReadMs = ms + 1000u;
            }
        }
        value = configValue;
    }
    if (factSource != source || factValue != value) {
        factSource = source;
        factValue = value;
        ++factSequence;
        if (getenv("CJGUI_LINUX_MOTION_TRACE")) {
            const char *names[] = { "config", "xsettings", "environment" };
            fprintf(stderr, "CJGUI_LINUX_MOTION_FACT seq=%llu source=%s reduce=%d\n",
                    (unsigned long long)factSequence, names[source], value);
        }
    }
    if (seq) *seq = factSequence;
    if (reduce) *reduce = factValue;
}
