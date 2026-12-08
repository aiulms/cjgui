#ifndef CJGUI_LINUX_TEXT_UTF8_H
#define CJGUI_LINUX_TEXT_UTF8_H

#include <stddef.h>
#include <stdint.h>

#if defined(__GNUC__)
#define CJGUI_LINUX_TEXT_UTF8_PRIVATE __attribute__((visibility("hidden")))
#else
#define CJGUI_LINUX_TEXT_UTF8_PRIVATE
#endif

/* Internal scalar decoding and line-break classification used by the Linux
 * text layout module. The decoder preserves the existing replacement-scalar
 * behavior for malformed input. */
CJGUI_LINUX_TEXT_UTF8_PRIVATE uint32_t cjgui_linux_text_utf8_next(
    const uint8_t *bytes, size_t length, size_t *offset);
CJGUI_LINUX_TEXT_UTF8_PRIVATE int cjgui_linux_text_utf8_is_space(uint32_t codepoint);
CJGUI_LINUX_TEXT_UTF8_PRIVATE int cjgui_linux_text_utf8_is_breakable(uint32_t codepoint);
CJGUI_LINUX_TEXT_UTF8_PRIVATE int cjgui_linux_text_utf8_is_combining(uint32_t codepoint);

#undef CJGUI_LINUX_TEXT_UTF8_PRIVATE

#endif
