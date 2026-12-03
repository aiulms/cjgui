// Bounded scene-batch counterexamples. These are process-global test facts; the
// production archive does not define them, and the Cangjie framework never
// references them outside this file.
static _Atomic(uint32_t) gCjguiTestSceneBatchFailAfter = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkCalls = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkLastCount = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkMaxCount = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkLastStringBytes = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkMaxStringBytes = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkTotalStringBytes = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkLastPayloadBytes = 0;
static _Atomic(uint64_t) gCjguiTestOwnerFixtureSerial = 0;
static _Atomic(uint64_t) gCjguiTestOwnerFixtureActive = 0;
static _Atomic(bool) gCjguiTestOwnerFixtureDone = false;
static _Atomic(bool) gCjguiTestOwnerFixtureLoopReady = false;
static bool gCjguiTestOwnerFixturePreviousDispatch = false;
static bool gCjguiTestOwnerFixturePreviousLoop = false;
uint64_t cjgui_internal_renderer_test_owner_fixture_begin(void) {
    if (!CjguiIsMainThread() || atomic_load(&gCjguiTestOwnerFixtureActive)) return 0;
    uint64_t serial = atomic_fetch_add(&gCjguiTestOwnerFixtureSerial, 1) + 1;
    if (!serial) return 0;
    gCjguiTestOwnerFixturePreviousDispatch = atomic_load(&gCjguiMainThreadDispatchEnabled);
    gCjguiTestOwnerFixturePreviousLoop = atomic_load(&gCjguiLauncherOwnsEventLoop);
    atomic_store(&gCjguiTestOwnerFixtureDone, false);
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, false);
    atomic_store(&gCjguiTestOwnerFixtureActive, serial);
    cjgui_internal_renderer_enable_main_thread_dispatch();
    return serial;
}
uint32_t cjgui_internal_renderer_test_owner_fixture_loop_ready(uint64_t serial) {
    return serial && atomic_load(&gCjguiTestOwnerFixtureActive) == serial &&
        atomic_load(&gCjguiTestOwnerFixtureLoopReady) && !CjguiIsMainThread();
}
void cjgui_internal_renderer_test_owner_fixture_complete(uint64_t serial) {
    if (serial && atomic_load(&gCjguiTestOwnerFixtureActive) == serial) {
        atomic_store(&gCjguiTestOwnerFixtureDone, true);
        CFRunLoopWakeUp(CFRunLoopGetMain());
    }
}
void cjgui_internal_renderer_test_owner_fixture_run(uint64_t serial) {
    if (!CjguiIsMainThread() || !serial || atomic_load(&gCjguiTestOwnerFixtureActive) != serial) abort();
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, true);
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 10.0;
    while (!atomic_load(&gCjguiTestOwnerFixtureDone)) {
        if (CFAbsoluteTimeGetCurrent() >= deadline) {
            fprintf(stderr, "CJGUI_TEST_OWNER_FIXTURE timeout serial=%llu\n", (unsigned long long)serial);
            abort(); // retain a real failing process; never abandon a live owner
        }
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    }
    atomic_store(&gCjguiMainThreadDispatchEnabled, gCjguiTestOwnerFixturePreviousDispatch);
    atomic_store(&gCjguiLauncherOwnsEventLoop, gCjguiTestOwnerFixturePreviousLoop);
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, false);
    atomic_store(&gCjguiTestOwnerFixtureActive, 0);
}

void cjgui_internal_renderer_test_set_scene_batch_fail_after(uint32_t after) {
    atomic_store_explicit(&gCjguiTestSceneBatchFailAfter, after, memory_order_release);
}
void cjgui_internal_renderer_test_reset_scene_batch_chunk_calls(void) {
    atomic_store_explicit(&gCjguiTestSceneBatchChunkCalls, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastCount, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkMaxCount, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkTotalStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastPayloadBytes, 0, memory_order_release);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_calls(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkCalls, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_last_count(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastCount, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_max_count(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxCount, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_last_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastStringBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_max_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_total_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkTotalStringBytes, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_last_payload_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastPayloadBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_staged_scene_node_row_key_hash(uint32_t nodeIndex, uint64_t *outLength) {
    if (outLength) *outLength = 0;
    for (NSUInteger sessionIndex = 0; sessionIndex < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]);
         sessionIndex++) {
        CJGuiInternalSession *ctx = gCjguiSessions[sessionIndex];
        if (!ctx || ctx.destroyed || ctx.stagedComposableNodes.count <= nodeIndex) continue;
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[nodeIndex];
        const char *utf8 = node.semanticRowKey.UTF8String;
        if (!utf8) utf8 = "";
        uint64_t hash = 14695981039346656037ULL;
        size_t length = 0;
        while (utf8[length] != '\0') {
            hash ^= (uint64_t)(unsigned char)utf8[length];
            hash *= 1099511628211ULL;
            length++;
        }
        if (outLength) *outLength = (uint64_t)length;
        return hash;
    }
    return 0;
}
uint32_t cjgui_internal_renderer_test_staged_scene_candidate_nodes(void) {
    uint32_t total = 0;
    for (NSUInteger index = 0; index < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]); index++) {
        CJGuiInternalSession *ctx = gCjguiSessions[index];
        if (ctx && !ctx.destroyed) total += (uint32_t)ctx.stagedComposableNodes.count;
    }
    return total;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_set_main_thread_dispatch_enabled(int enabled) {
    // Only a launcher-owned, already-running AppKit loop may be gated. A bare
    // cjc process has no main-queue consumer and must not dispatch_sync here.
    if (!atomic_load_explicit(&gCjguiLauncherOwnsEventLoop, memory_order_acquire))
        return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    if (CjguiIsMainThread()) {
        gCjguiMainThreadDispatchEnabled = enabled != 0;
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            gCjguiMainThreadDispatchEnabled = enabled != 0;
        });
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
