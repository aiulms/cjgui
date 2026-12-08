#ifndef CJGUI_LINUX_UTIL_H
#define CJGUI_LINUX_UTIL_H

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Trace switches are opt-in: an explicitly empty or "0" value disables them,
// unlike a bare getenv() existence check.
static inline int cjgui_linux_trace_flag(const char *name) {
    const char *value = getenv(name);
    if (value == NULL || value[0] == '\0' || strcmp(value, "0") == 0) return 0;
    return 1;
}

static inline char *cjgui_linux_strdup(const char *value) {
    if (!value) return NULL;
    size_t length = strlen(value);
    char *copy = (char *)malloc(length + 1u);
    if (!copy) return NULL;
    memcpy(copy, value, length + 1u);
    return copy;
}

static inline void cjgui_linux_strfree(char **slot) {
    if (slot && *slot) {
        free(*slot);
        *slot = NULL;
    }
}

static inline void cjgui_linux_replace(char **slot, const char *value) {
    char *copy = cjgui_linux_strdup(value);
    cjgui_linux_strfree(slot);
    *slot = copy;
}

// UTF-8 <-> UTF-16 换算（BMP 之外按代理对计 2 个 UTF-16 单元）。事件里的
// selectionStart/End 与 replacement*16 都是 UTF-16 单位，与共同层一致。

static inline uint32_t cjgui_linux_utf8_scalar(const char *text, size_t length, size_t *index) {
    const unsigned char *p = (const unsigned char *)text + *index;
    size_t remaining = length - *index;
    if (remaining == 0u) return 0u;
    unsigned char first = p[0];
    if (first < 0x80u) { *index += 1u; return first; }
    uint32_t value = 0u; size_t need = 0u;
    if ((first & 0xE0u) == 0xC0u) { value = first & 0x1Fu; need = 1u; }
    else if ((first & 0xF0u) == 0xE0u) { value = first & 0x0Fu; need = 2u; }
    else if ((first & 0xF8u) == 0xF0u) { value = first & 0x07u; need = 3u; }
    else { *index += 1u; return 0xFFFDu; }
    if (remaining < need + 1u) { *index = length; return 0xFFFDu; }
    for (size_t i = 1u; i <= need; i += 1u) {
        if ((p[i] & 0xC0u) != 0x80u) { *index += 1u; return 0xFFFDu; }
        value = (value << 6) | (uint32_t)(p[i] & 0x3Fu);
    }
    *index += need + 1u;
    return value;
}

static inline uint32_t cjgui_linux_utf16_length(const char *text, size_t length) {
    uint32_t units = 0u; size_t index = 0u;
    while (index < length) {
        uint32_t scalar = cjgui_linux_utf8_scalar(text, length, &index);
        units += (scalar > 0xFFFFu) ? 2u : 1u;
    }
    return units;
}

// UTF-16 单位数 -> 字节偏移；越界时返回长度。
static inline size_t cjgui_linux_byte_offset_for_utf16(const char *text, size_t length, uint32_t units) {
    uint32_t seen = 0u; size_t index = 0u;
    while (index < length && seen < units) {
        size_t start = index;
        uint32_t scalar = cjgui_linux_utf8_scalar(text, length, &index);
        seen += (scalar > 0xFFFFu) ? 2u : 1u;
        if (seen > units) return start;   // 落在代理对中间：不切开
    }
    return index;
}

static inline uint32_t cjgui_linux_utf16_for_byte_offset(const char *text, size_t length, size_t offset) {
    if (offset > length) offset = length;
    return cjgui_linux_utf16_length(text, offset);
}

#endif
