#ifndef CJGUI_LINUX_MOTION_SETTINGS_H
#define CJGUI_LINUX_MOTION_SETTINGS_H

#include <X11/Xlib.h>
#include <stdint.h>

typedef struct CjguiLinuxMotionSettings {
    Window root;
    Window manager;
    Atom managerMessage;
    Atom selection;
    Atom settings;
    int hasDesktopValue;
    int desktopValue;
} CjguiLinuxMotionSettings;

void cjgui_linux_motion_settings_start(CjguiLinuxMotionSettings *state, Display *display, int screen);
int cjgui_linux_motion_settings_event(CjguiLinuxMotionSettings *state, Display *display, const XEvent *event);
void cjgui_linux_motion_settings_value(const CjguiLinuxMotionSettings *state, uint64_t *seq, int32_t *reduce);
int cjgui_linux_motion_settings_parse(const unsigned char *data, unsigned long size, int *reduce);

// Settings.ini fallback and explicit process overrides use the existing
// platform reader. CONFIG is sampled by the owner at a bounded interval.
int cjgui_linux_motion_override(int *value);
int cjgui_linux_motion_configuration(void);

#endif
