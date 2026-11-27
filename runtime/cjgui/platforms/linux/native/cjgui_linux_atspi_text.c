#include "cjgui_linux_atspi_text.h"

#include <stdlib.h>
#include <string.h>

#define TEXT_INTERFACE "org.a11y.atspi.Text"
#define EDITABLE_INTERFACE "org.a11y.atspi.EditableText"

/* Bound work and copies on the owner pump. A large value does not become a
 * shorter successful reply. Callers can page GetText for views under the
 * scan limit; the owner still sets the actual field edit limits. */
#define TEXT_SCAN_LIMIT (1024u * 1024u)
#define TEXT_MESSAGE_LIMIT (64u * 1024u)

typedef struct {
    const char *bytes;
    size_t length;
    int32_t count;
    int32_t anchor;
    int32_t caret;
    uint32_t utf16_length;
} Text;

typedef struct {
    size_t byte;
    uint32_t utf16;
} TextPoint;

/* Offsets in the system interface are Unicode scalar boundaries. Reject
 * overlong UTF-8, surrogates, embedded NUL and incomplete trailing sequences. */
static int next_scalar(const char *text, size_t length, size_t *offset, uint32_t *value) {
    const unsigned char *p = (const unsigned char *)text + *offset;
    const unsigned char first = p[0];
    size_t width;
    uint32_t scalar;
    uint32_t minimum;
    if (first > 0u && first < 0x80u) {
        *value = first;
        *offset += 1u;
        return 1;
    }
    if (first >= 0xc2u && first <= 0xdfu) {
        width = 2u;
        scalar = first & 0x1fu;
        minimum = 0x80u;
    } else if (first >= 0xe0u && first <= 0xefu) {
        width = 3u;
        scalar = first & 0x0fu;
        minimum = 0x800u;
    } else if (first >= 0xf0u && first <= 0xf4u) {
        width = 4u;
        scalar = first & 0x07u;
        minimum = 0x10000u;
    } else {
        return 0;
    }
    if (width > length - *offset) {
        return 0;
    }
    for (size_t n = 1; n < width; ++n) {
        if ((p[n] & 0xc0u) != 0x80u) {
            return 0;
        }
        scalar = (scalar << 6) | (p[n] & 0x3fu);
    }
    if (scalar < minimum || scalar > 0x10ffffu || (scalar >= 0xd800u && scalar <= 0xdfffu)) {
        return 0;
    }
    *value = scalar;
    *offset += width;
    return 1;
}

static int inspect_text(Text *text, int32_t anchor_utf16, int32_t caret_utf16) {
    if (!text->bytes && text->length) {
        return 0;
    }
    text->anchor = text->caret = -1;
    for (size_t byte = 0u;;) {
        if ((int32_t)text->utf16_length == anchor_utf16) {
            text->anchor = text->count;
        }
        if ((int32_t)text->utf16_length == caret_utf16) {
            text->caret = text->count;
        }
        if (byte == text->length) {
            return 1;
        }
        uint32_t scalar;
        if (!next_scalar(text->bytes, text->length, &byte, &scalar)) {
            return 0;
        }
        text->count += 1;
        text->utf16_length += scalar > 0xffffu ? 2u : 1u;
    }
}

int32_t cjgui_linux_atspi_text_scalar_offset(const char *text, size_t length, int32_t utf16_offset) {
    if (utf16_offset < 0 || length > TEXT_SCAN_LIMIT) {
        return -1;
    }
    Text view = {.bytes = text, .length = length};
    return inspect_text(&view, -1, utf16_offset) ? view.caret : -1;
}

static int selected_range(const Text *text, int32_t *start, int32_t *end) {
    if (text->anchor < 0 || text->caret < 0 || text->anchor == text->caret) {
        *start = *end = 0;
        return 0;
    }
    *start = text->anchor < text->caret ? text->anchor : text->caret;
    *end = text->anchor < text->caret ? text->caret : text->anchor;
    return 1;
}

void cjgui_linux_atspi_text_selection_range(const char *text, size_t length, int32_t anchor_utf16,
                                            int32_t caret_utf16, int32_t *start, int32_t *end) {
    *start = *end = 0;
    if (anchor_utf16 < 0 || caret_utf16 < 0 || anchor_utf16 == caret_utf16 || length > TEXT_SCAN_LIMIT) {
        return;
    }
    Text view = {.bytes = text, .length = length};
    if (inspect_text(&view, anchor_utf16, caret_utf16)) {
        (void)selected_range(&view, start, end);
    }
}

static TextPoint point_at(const Text *text, int32_t offset) {
    TextPoint point = {0};
    /* The caller already validated the complete view and the scalar range. */
    for (int32_t current = 0; current < offset; ++current) {
        uint32_t scalar = 0u;
        (void)next_scalar(text->bytes, text->length, &point.byte, &scalar);
        point.utf16 += scalar > 0xffffu ? 2u : 1u;
    }
    return point;
}

static DBusMessage *invalid_args(DBusMessage *request) {
    return dbus_message_new_error(request, DBUS_ERROR_INVALID_ARGS, "Invalid text offsets or arguments");
}

static DBusMessage *limits_exceeded(DBusMessage *request) {
    return dbus_message_new_error(request, DBUS_ERROR_LIMITS_EXCEEDED,
                                  "Text request exceeds the bridge byte limit");
}

static DBusMessage *unknown_method(DBusMessage *request) {
    return dbus_message_new_error(request, DBUS_ERROR_UNKNOWN_METHOD, "The text method is not supported");
}

static DBusMessage *basic_reply(DBusMessage *request, int type, const void *value) {
    DBusMessage *reply = dbus_message_new_method_return(request);
    if (reply && !dbus_message_append_args(reply, type, value, DBUS_TYPE_INVALID)) {
        dbus_message_unref(reply);
        return NULL;
    }
    return reply;
}

static DBusMessage *int_reply(DBusMessage *request, dbus_int32_t value) {
    return basic_reply(request, DBUS_TYPE_INT32, &value);
}

static DBusMessage *bool_reply(DBusMessage *request, int value) {
    dbus_bool_t result = value != 0;
    return basic_reply(request, DBUS_TYPE_BOOLEAN, &result);
}

static DBusMessage *selection_reply(DBusMessage *request, int32_t start, int32_t end) {
    DBusMessage *reply = dbus_message_new_method_return(request);
    if (reply && !dbus_message_append_args(reply, DBUS_TYPE_INT32, &start, DBUS_TYPE_INT32, &end,
                                           DBUS_TYPE_INVALID)) {
        dbus_message_unref(reply);
        return NULL;
    }
    return reply;
}

static DBusMessage *text_reply(DBusMessage *request, const Text *text, int32_t start, int32_t end) {
    if (end == -1) {
        end = text->count;
    }
    if (start < 0 || start > end || end > text->count) {
        return invalid_args(request);
    }
    TextPoint first = point_at(text, start);
    TextPoint last = point_at(text, end);
    size_t length = last.byte - first.byte;
    if (length > TEXT_MESSAGE_LIMIT) {
        return limits_exceeded(request);
    }
    char *value = malloc(length + 1u);
    if (!value) {
        return NULL;
    }
    if (length) {
        memcpy(value, text->bytes + first.byte, length);
    }
    value[length] = '\0';
    DBusMessage *reply = basic_reply(request, DBUS_TYPE_STRING, &value);
    free(value);
    return reply;
}

typedef struct {
    const char *name;
    int type;
    const void *value;
} TextProperty;

static int append_variant(DBusMessageIter *parent, const TextProperty *property) {
    DBusMessageIter variant;
    const char *signature = property->type == DBUS_TYPE_INT32 ? "i" : "u";
    return dbus_message_iter_open_container(parent, DBUS_TYPE_VARIANT, signature, &variant) &&
           dbus_message_iter_append_basic(&variant, property->type, property->value) &&
           dbus_message_iter_close_container(parent, &variant);
}

static DBusMessage *properties_reply(DBusMessage *request, const Text *text, int is_editable,
                                     const char *name) {
    const dbus_uint32_t version = 1u;
    const TextProperty properties[] = {
        {"version", DBUS_TYPE_UINT32, &version},
        {"CharacterCount", DBUS_TYPE_INT32, &text->count},
        {"CaretOffset", DBUS_TYPE_INT32, &text->caret},
    };
    const size_t count = is_editable ? 1u : sizeof(properties) / sizeof(properties[0]);
    DBusMessage *reply = dbus_message_new_method_return(request);
    if (!reply) {
        return NULL;
    }
    DBusMessageIter iter;
    dbus_message_iter_init_append(reply, &iter);
    if (name) {
        for (size_t i = 0u; i < count; ++i) {
            if (strcmp(name, properties[i].name) != 0) {
                continue;
            }
            if (append_variant(&iter, &properties[i])) {
                return reply;
            }
            dbus_message_unref(reply);
            return NULL;
        }
        dbus_message_unref(reply);
        return dbus_message_new_error(request, DBUS_ERROR_UNKNOWN_PROPERTY, "Unknown text property");
    }
    DBusMessageIter array;
    if (dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &array)) {
        size_t i;
        for (i = 0u; i < count; ++i) {
            DBusMessageIter entry;
            if (!dbus_message_iter_open_container(&array, DBUS_TYPE_DICT_ENTRY, NULL, &entry) ||
                !dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &properties[i].name) ||
                !append_variant(&entry, &properties[i]) ||
                !dbus_message_iter_close_container(&array, &entry)) {
                break;
            }
        }
        if (i == count && dbus_message_iter_close_container(&iter, &array)) {
            return reply;
        }
    }
    dbus_message_unref(reply);
    return NULL;
}

static DBusMessage *submit_selection(DBusMessage *request, const Text *text, int enabled, int32_t anchor,
                                     int32_t caret, CjguiLinuxAtspiTextSubmit submit, void *context) {
    if (!enabled || !submit || anchor < 0 || caret < 0 || anchor > text->count || caret > text->count) {
        return bool_reply(request, 0);
    }
    uint32_t a = point_at(text, anchor).utf16;
    uint32_t c = point_at(text, caret).utf16;
    return bool_reply(request, submit(context, CJGUI_LINUX_ATSPI_TEXT_SET_SELECTION, a, c, NULL, 0u));
}

static DBusMessage *handle_text(DBusMessage *request, const Text *text, int enabled,
                                CjguiLinuxAtspiTextSubmit submit, void *context) {
    const char *member = dbus_message_get_member(request);
    int32_t selection_start, selection_end;
    const int selected = selected_range(text, &selection_start, &selection_end);
    dbus_int32_t a, b, index;
    if (strcmp(member, "GetText") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &a, DBUS_TYPE_INT32, &b,
                                   DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        return text_reply(request, text, a, b);
    }
    if (strcmp(member, "GetCharacterAtOffset") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &a, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        if (a < 0 || a >= text->count) {
            return int_reply(request, 0);
        }
        TextPoint point = point_at(text, a);
        uint32_t scalar = 0u;
        (void)next_scalar(text->bytes, text->length, &point.byte, &scalar);
        return int_reply(request, (int32_t)scalar);
    }
    if (strcmp(member, "GetNSelections") == 0) {
        if (!dbus_message_has_signature(request, "")) {
            return invalid_args(request);
        }
        return int_reply(request, selected);
    }
    if (strcmp(member, "GetSelection") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &index, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        if (index != 0 || !selected) {
            return selection_reply(request, 0, 0);
        }
        return selection_reply(request, selection_start, selection_end);
    }
    if (strcmp(member, "SetCaretOffset") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &a, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        b = a;
    } else if (strcmp(member, "AddSelection") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &a, DBUS_TYPE_INT32, &b,
                                   DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        if (selected || a == b) {
            return bool_reply(request, 0);
        }
    } else if (strcmp(member, "SetSelection") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &index, DBUS_TYPE_INT32, &a,
                                   DBUS_TYPE_INT32, &b, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        if (index != 0 || !selected) {
            return bool_reply(request, 0);
        }
    } else if (strcmp(member, "RemoveSelection") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &index, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        if (index != 0 || !selected) {
            return bool_reply(request, 0);
        }
        a = b = text->caret;
    } else {
        return unknown_method(request);
    }
    return submit_selection(request, text, enabled, a, b, submit, context);
}

static DBusMessage *handle_editable(DBusMessage *request, const Text *text, int allowed,
                                    CjguiLinuxAtspiTextSubmit submit, void *context) {
    const char *member = dbus_message_get_member(request);
    const char *replacement = "";
    dbus_int32_t start, end, byte_length = -1;
    if (strcmp(member, "SetTextContents") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_STRING, &replacement, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        start = 0;
        end = text->count;
    } else if (strcmp(member, "InsertText") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &start, DBUS_TYPE_STRING, &replacement,
                                   DBUS_TYPE_INT32, &byte_length, DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
        end = start;
    } else if (strcmp(member, "DeleteText") == 0) {
        if (!dbus_message_get_args(request, NULL, DBUS_TYPE_INT32, &start, DBUS_TYPE_INT32, &end,
                                   DBUS_TYPE_INVALID)) {
            return invalid_args(request);
        }
    } else {
        return unknown_method(request);
    }
    if (!allowed || !submit || start < 0 || start > end || end > text->count || byte_length < -1) {
        return bool_reply(request, 0);
    }
    size_t maximum = TEXT_MESSAGE_LIMIT + 1u;
    if (byte_length >= 0 && (size_t)byte_length < maximum) {
        maximum = (size_t)byte_length;
    }
    size_t size = 0u;
    while (size < maximum && replacement[size] != '\0') {
        ++size;
    }
    if (size > TEXT_MESSAGE_LIMIT) {
        return bool_reply(request, 0);
    }
    for (size_t byte = 0u; byte < size;) {
        uint32_t scalar;
        if (!next_scalar(replacement, size, &byte, &scalar)) {
            return bool_reply(request, 0);
        }
    }
    uint32_t first = point_at(text, start).utf16;
    uint32_t last = end == text->count ? text->utf16_length : point_at(text, end).utf16;
    return bool_reply(request,
                      submit(context, CJGUI_LINUX_ATSPI_TEXT_REPLACE, first, last, replacement, size));
}

DBusMessage *cjgui_linux_atspi_text_reply(DBusMessage *request, const CjguiLinuxAtspiTextView *view,
                                          CjguiLinuxAtspiTextSubmit submit, void *context) {
    if (!request || dbus_message_get_type(request) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return NULL;
    }
    const char *interface = dbus_message_get_interface(request);
    const char *member = dbus_message_get_member(request);
    if (!interface || !member) {
        return NULL;
    }
    const int properties = strcmp(interface, DBUS_INTERFACE_PROPERTIES) == 0;
    const char *property = NULL;
    if (properties) {
        if (strcmp(member, "Get") == 0) {
            if (!dbus_message_get_args(request, NULL, DBUS_TYPE_STRING, &interface, DBUS_TYPE_STRING,
                                       &property, DBUS_TYPE_INVALID)) {
                return NULL;
            }
        } else if (strcmp(member, "GetAll") == 0) {
            if (!dbus_message_get_args(request, NULL, DBUS_TYPE_STRING, &interface, DBUS_TYPE_INVALID)) {
                return NULL;
            }
        } else {
            return NULL;
        }
    }
    const int is_editable = strcmp(interface, EDITABLE_INTERFACE) == 0;
    if (!is_editable && strcmp(interface, TEXT_INTERFACE) != 0) {
        return NULL;
    }
    if (!view) {
        return dbus_message_new_error(request, DBUS_ERROR_UNKNOWN_OBJECT, "No accepted text view");
    }
    if (properties && is_editable && !view->editable) {
        return dbus_message_new_error(request, DBUS_ERROR_UNKNOWN_INTERFACE,
                                      "The field does not expose EditableText");
    }
    if (view->text_length > TEXT_SCAN_LIMIT) {
        return limits_exceeded(request);
    }
    Text text = {.bytes = view->text, .length = view->text_length};
    if (!inspect_text(&text, view->anchor_utf16, view->caret_utf16)) {
        return invalid_args(request);
    }
    if (properties) {
        return properties_reply(request, &text, is_editable, property);
    }
    /* The call below can publish a new accepted scene and invalidate the view. */
    return is_editable ? handle_editable(request, &text, view->enabled && view->editable, submit, context)
                       : handle_text(request, &text, view->enabled, submit, context);
}
