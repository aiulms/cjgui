#ifndef CJGUI_LINUX_ATSPI_TEXT_H
#define CJGUI_LINUX_ATSPI_TEXT_H

#include <dbus/dbus.h>
#include <stddef.h>
#include <stdint.h>

typedef struct CjguiLinuxAtspiTextView {
    const char *text;
    size_t text_length;
    int32_t caret_utf16;
    int32_t anchor_utf16;
    int enabled;
    int editable;
} CjguiLinuxAtspiTextView;

typedef enum CjguiLinuxAtspiTextCommand {
    CJGUI_LINUX_ATSPI_TEXT_SET_SELECTION = 1,
    CJGUI_LINUX_ATSPI_TEXT_REPLACE = 2
} CjguiLinuxAtspiTextCommand;

/* This callback runs synchronously on the owner thread. The text view may
 * expire on submission. For SET_SELECTION the first point is the anchor and
 * the second is the caret. For REPLACE the points are an ordered half-open
 * range and the replacement is a borrowed UTF-8 span of the stated size. */
typedef int (*CjguiLinuxAtspiTextSubmit)(void *context, CjguiLinuxAtspiTextCommand command,
                                         uint32_t start_or_anchor_utf16, uint32_t end_or_caret_utf16,
                                         const char *replacement, size_t replacement_length);

/* Returns a new reply for Text, EditableText or their Properties requests.
 * Other interfaces are unhandled. The caller owns the returned message. */
DBusMessage *cjgui_linux_atspi_text_reply(DBusMessage *request, const CjguiLinuxAtspiTextView *view,
                                          CjguiLinuxAtspiTextSubmit submit, void *context);

/* A null text pointer is valid only for an empty view. Unavailable carets and
 * invalid (including inside a UTF-16 surrogate pair) offsets produce -1. */
int32_t cjgui_linux_atspi_text_scalar_offset(const char *text, size_t length, int32_t utf16_offset);

/* Match Text.GetSelection: an ordered scalar range, or 0:0 for no selection. */
void cjgui_linux_atspi_text_selection_range(const char *text, size_t length, int32_t anchor_utf16,
                                            int32_t caret_utf16, int32_t *start, int32_t *end);

#endif
