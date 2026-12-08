// Stateless UTF-8 scalar decoding and the current Linux text line-break
// classification. Layout arrays, shaping, selection, and all mutable state
// remain owned by cjgui_linux_text.c.

#include "cjgui_linux_text_utf8.h"

uint32_t cjgui_linux_text_utf8_next(const uint8_t *s, size_t len, size_t *io) {
    size_t i = *io;
    uint8_t b = s[i];
    uint32_t cp = 0xFFFD;
    size_t adv = 1;
    if (b < 0x80) {
        cp = b;
    } else if ((b & 0xE0) == 0xC0) {
        if (i + 1 < len && (s[i + 1] & 0xC0) == 0x80) {
            cp = ((uint32_t)(b & 0x1Fu) << 6) | (uint32_t)(s[i + 1] & 0x3Fu);
            adv = 2;
            if (cp < 0x80) cp = 0xFFFD;
        }
    } else if ((b & 0xF0) == 0xE0) {
        if (i + 2 < len && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80) {
            cp = ((uint32_t)(b & 0x0Fu) << 12) | ((uint32_t)(s[i + 1] & 0x3Fu) << 6) |
                 (uint32_t)(s[i + 2] & 0x3Fu);
            adv = 3;
            if (cp < 0x800) cp = 0xFFFD;
        }
    } else if ((b & 0xF8) == 0xF0) {
        if (i + 3 < len && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80 &&
            (s[i + 3] & 0xC0) == 0x80) {
            cp = ((uint32_t)(b & 0x07u) << 18) | ((uint32_t)(s[i + 1] & 0x3Fu) << 12) |
                 ((uint32_t)(s[i + 2] & 0x3Fu) << 6) | (uint32_t)(s[i + 3] & 0x3Fu);
            adv = 4;
            if (cp < 0x10000 || cp > 0x10FFFF) cp = 0xFFFD;
        }
    }
    *io = i + adv;
    return cp;
}

int cjgui_linux_text_utf8_is_space(uint32_t cp) {
    if (cp == 0x20 || cp == 0x09 || cp == 0xA0) return 1;
    if (cp >= 0x2000 && cp <= 0x200A) return 1;
    if (cp == 0x202F || cp == 0x205F || cp == 0x3000) return 1;
    return 0;
}

// CJK / 假名 / 谚文 / 全角 / emoji：可以逐字断行。
int cjgui_linux_text_utf8_is_breakable(uint32_t cp) {
    if (cp >= 0x1100 && cp <= 0x11FF) return 1;
    if (cp >= 0x2E80 && cp <= 0x303F) return 1;
    if (cp >= 0x3040 && cp <= 0x33FF) return 1;
    if (cp >= 0x3400 && cp <= 0x4DBF) return 1;
    if (cp >= 0x4E00 && cp <= 0x9FFF) return 1;
    if (cp >= 0xA960 && cp <= 0xA97F) return 1;
    if (cp >= 0xAC00 && cp <= 0xD7AF) return 1;
    if (cp >= 0xF900 && cp <= 0xFAFF) return 1;
    if (cp >= 0xFE30 && cp <= 0xFE4F) return 1;
    if (cp >= 0xFF00 && cp <= 0xFF60) return 1;
    if (cp >= 0xFFE0 && cp <= 0xFFE6) return 1;
    if (cp >= 0x1F300 && cp <= 0x1FAFF) return 1;
    if (cp >= 0x20000 && cp <= 0x3134F) return 1;
    return 0;
}

// 组合记号：换族时不要把它和基字拆到两个 run 里。
int cjgui_linux_text_utf8_is_combining(uint32_t cp) {
    if (cp >= 0x0300 && cp <= 0x036F) return 1;
    if (cp >= 0x1AB0 && cp <= 0x1AFF) return 1;
    if (cp >= 0x1DC0 && cp <= 0x1DFF) return 1;
    if (cp >= 0x20D0 && cp <= 0x20FF) return 1;
    if (cp >= 0xFE00 && cp <= 0xFE0F) return 1;  // 变体选择符
    if (cp >= 0xFE20 && cp <= 0xFE2F) return 1;
    return 0;
}
