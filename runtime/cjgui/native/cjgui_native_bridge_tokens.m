#import "cjgui_native_bridge.h"
#include <pthread.h>

// Owns the bounded native token namespace and generation transitions.

typedef struct CjguiNativeBridgeTokenTableEntry {
    uint32_t generation;
    uint8_t active;
} CjguiNativeBridgeTokenTableEntry;

typedef struct CjguiNativeBridgeDecodedToken {
    uint32_t slot_index;
    uint32_t generation;
    int32_t classification;
} CjguiNativeBridgeDecodedToken;


static pthread_mutex_t g_cjgui_native_bridge_token_table_mutex =
    PTHREAD_MUTEX_INITIALIZER;
static CjguiNativeBridgeTokenTableEntry
    g_cjgui_native_bridge_token_table[CJGUI_NATIVE_BRIDGE_TOKEN_TABLE_CAPACITY];

static uint64_t token_table_make_token(
    uint32_t slot_index,
    uint32_t generation
) {
    return ((uint64_t)generation << CJGUI_NATIVE_BRIDGE_TOKEN_SLOT_BITS) |
        (uint64_t)(slot_index + 1u);
}

static CjguiNativeBridgeDecodedToken token_table_decode_token(
    uint64_t token
) {
    if (token == CJGUI_NATIVE_BRIDGE_TOKEN_INVALID) {
        return (CjguiNativeBridgeDecodedToken){
            0u,
            0u,
            CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_INVALID
        };
    }

    uint64_t encoded_slot = token & CJGUI_NATIVE_BRIDGE_TOKEN_SLOT_MASK;
    uint64_t encoded_generation =
        token >> CJGUI_NATIVE_BRIDGE_TOKEN_SLOT_BITS;
    if (encoded_slot == 0u ||
        encoded_slot > CJGUI_NATIVE_BRIDGE_TOKEN_TABLE_CAPACITY ||
        encoded_generation == 0u ||
        encoded_generation > UINT32_MAX) {
        return (CjguiNativeBridgeDecodedToken){
            0u,
            0u,
            CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_STALE
        };
    }

    return (CjguiNativeBridgeDecodedToken){
        (uint32_t)(encoded_slot - 1u),
        (uint32_t)encoded_generation,
        CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_VALID
    };
}

static uint32_t token_table_next_generation(uint32_t generation) {
    uint32_t next_generation = generation + 1u;
    return next_generation == 0u ? 1u : next_generation;
}


uint32_t cjgui_native_bridge_token_table_capacity(void) {
    return CJGUI_NATIVE_BRIDGE_TOKEN_TABLE_CAPACITY;
}

uint32_t cjgui_native_bridge_token_table_enabled(void) {
    return 1u;
}

int32_t cjgui_native_bridge_token_classify(uint64_t token) {
    CjguiNativeBridgeDecodedToken decoded =
        token_table_decode_token(token);
    if (decoded.classification != CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_VALID) {
        return decoded.classification;
    }

    pthread_mutex_lock(&g_cjgui_native_bridge_token_table_mutex);
    CjguiNativeBridgeTokenTableEntry entry =
        g_cjgui_native_bridge_token_table[decoded.slot_index];
    pthread_mutex_unlock(&g_cjgui_native_bridge_token_table_mutex);

    if (entry.active == 1u && entry.generation == decoded.generation) {
        return CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_VALID;
    }
    return CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_STALE;
}

uint64_t cjgui_native_bridge_token_issue(void) {
#if defined(__APPLE__)
    if (pthread_main_np() != 1) {
        return CJGUI_NATIVE_BRIDGE_TOKEN_INVALID;
    }
#endif

    pthread_mutex_lock(&g_cjgui_native_bridge_token_table_mutex);
    for (uint32_t slot_index = 0u;
         slot_index < CJGUI_NATIVE_BRIDGE_TOKEN_TABLE_CAPACITY;
         slot_index++) {
        if (g_cjgui_native_bridge_token_table[slot_index].active == 0u) {
            g_cjgui_native_bridge_token_table[slot_index].generation =
                token_table_next_generation(
                    g_cjgui_native_bridge_token_table[slot_index].generation
                );
            g_cjgui_native_bridge_token_table[slot_index].active = 1u;
            uint64_t token =
                token_table_make_token(
                    slot_index,
                    g_cjgui_native_bridge_token_table[slot_index].generation
                );
            pthread_mutex_unlock(&g_cjgui_native_bridge_token_table_mutex);
            return token;
        }
    }
    pthread_mutex_unlock(&g_cjgui_native_bridge_token_table_mutex);
    return CJGUI_NATIVE_BRIDGE_TOKEN_INVALID;
}

int32_t cjgui_native_bridge_token_revoke(uint64_t token) {
#if defined(__APPLE__)
    if (pthread_main_np() != 1) {
        return CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_MAIN_THREAD_REQUIRED;
    }
#endif

    CjguiNativeBridgeDecodedToken decoded =
        token_table_decode_token(token);
    if (decoded.classification != CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_VALID) {
        return decoded.classification;
    }

    pthread_mutex_lock(&g_cjgui_native_bridge_token_table_mutex);
    if (g_cjgui_native_bridge_token_table[decoded.slot_index].active != 1u ||
        g_cjgui_native_bridge_token_table[decoded.slot_index].generation !=
            decoded.generation) {
        pthread_mutex_unlock(&g_cjgui_native_bridge_token_table_mutex);
        return CJGUI_NATIVE_BRIDGE_TOKEN_CLASS_STALE;
    }

    g_cjgui_native_bridge_token_table[decoded.slot_index].active = 0u;
    g_cjgui_native_bridge_token_table[decoded.slot_index].generation =
        token_table_next_generation(
            g_cjgui_native_bridge_token_table[decoded.slot_index].generation
        );
    pthread_mutex_unlock(&g_cjgui_native_bridge_token_table_mutex);
    return CJGUI_NATIVE_BRIDGE_SKELETON_STATUS_OK;
}
