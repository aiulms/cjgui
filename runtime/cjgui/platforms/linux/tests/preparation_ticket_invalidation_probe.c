// C3 parity probe: a private-preparation ticket that is invalidated before
// presentation must be refused by name, the accepted scene must keep its old
// version and content, and a fresh ticket must be able to present.
//
// macOS holds a pending presentation ticket that can be invalidated while the
// scene is still unpublished. Linux presents synchronously, so the analogue is
// the composable preparation ticket: begin(P1) prepares a candidate, begin(P2)
// replaces the ticket id, and advance/promote/prepare(P1) must answer
// SCENE_STALE while the accepted scene still shows the previous version.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../native/cjgui_linux_session.c"

static int failures = 0;

static void check(int condition, const char *name) {
    printf("HARNESS %s %s\n", condition ? "PASS" : "FAIL", name);
    if (!condition) failures += 1;
}

static CjguiInternalRendererComposableNode probe_node(uint64_t nodeId, uint32_t kind) {
    CjguiInternalRendererComposableNode node;
    memset(&node, 0, sizeof(node));
    node.nodeId = nodeId;
    node.nodeKind = kind;
    node.width = 320.0;
    node.height = 24.0;
    return node;
}

static CjguiInternalRendererStatus probe_prepare(CjguiLinuxSession *session, uint64_t ticket,
                                                 uint32_t index, uint64_t nodeId, const char *value) {
    CjguiInternalRendererComposableNode node = probe_node(nodeId, CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT);
    node.projectionVersion = session->candidate.projectionVersion;
    return cjgui_internal_renderer_prepare_composable_node(session->token, ticket, index, &node, NULL,
                                                           "", value, "", "", "", "", "", "");
}

static const char *slot_value(const CjguiLinuxScene *scene, uint32_t index) {
    if (index >= scene->nodeCount || !scene->slots[index].value) return "";
    return scene->slots[index].value;
}

int main(void) {
    CjguiInternalRendererConfig config = {320, 180, .1, .1, .1, 1};
    CjguiInternalRendererStatus status;
    const uint64_t token = cjgui_internal_renderer_create(&config, &status);
    CjguiLinuxSession *session = cjgui_linux_lookup(token);
    check(status == CJGUI_INTERNAL_RENDERER_OK && session, "open_window");
    if (!session) return 2;
    for (int retry = 0; retry < 100 && !cjgui_linux_window_is_mapped(session->window); ++retry) {
        CjguiLinuxWindowEvent events[12];
        uint32_t count = 0;
        cjgui_linux_window_pump(session->window, events, 12, 20, &count);
    }

    // Accepted v1: a complete private-preparation cycle.
    check(cjgui_internal_renderer_begin_composable_preparation(session->token, 101u, 0u, 1u, 2u) ==
              CJGUI_INTERNAL_RENDERER_OK,
          "v1_begin");
    check(probe_prepare(session, 101u, 0u, 500u, "v1-body-a") == CJGUI_INTERNAL_RENDERER_OK,
          "v1_prepare_a");
    check(probe_prepare(session, 101u, 1u, 501u, "v1-body-b") == CJGUI_INTERNAL_RENDERER_OK,
          "v1_prepare_b");
    {
        uint32_t ready = 0u;
        check(cjgui_internal_renderer_advance_composable_preparation(session->token, 101u, UINT64_MAX, &ready) ==
                  CJGUI_INTERNAL_RENDERER_OK && ready == 1u,
              "v1_advance_ready");
    }
    check(cjgui_internal_renderer_promote_composable_preparation(session->token, 101u) ==
              CJGUI_INTERNAL_RENDERER_OK,
          "v1_promote");
    check(!session->accepted.valid, "v1_promotion_still_private");
    check(cjgui_internal_renderer_present_composable_scene(token, NULL) == CJGUI_INTERNAL_RENDERER_OK,
          "v1_present");
    check(session->accepted.valid && session->accepted.projectionVersion == 1u &&
              session->accepted.nodeCount == 2u &&
              strcmp(slot_value(&session->accepted, 0u), "v1-body-a") == 0 &&
              strcmp(slot_value(&session->accepted, 1u), "v1-body-b") == 0,
          "v1_accepted_content");

    // P1 stages a v2 candidate but does not present yet.
    check(cjgui_internal_renderer_begin_composable_preparation(session->token, 201u, 1u, 2u, 2u) ==
              CJGUI_INTERNAL_RENDERER_OK,
          "p1_begin");
    check(probe_prepare(session, 201u, 0u, 500u, "v2-ready") == CJGUI_INTERNAL_RENDERER_OK,
          "p1_prepare");
    check(session->candidate.valid && session->candidate.projectionVersion == 2u &&
              strcmp(slot_value(&session->candidate, 0u), "v2-ready") == 0,
          "p1_candidate_staged");

    // P2 begins before P1 presents: the new ticket id invalidates P1, and the
    // submit-phase configure only advances the projection version of the
    // still-pending candidate (no slot wipe, no ticket clear).
    check(cjgui_internal_renderer_begin_composable_preparation(session->token, 202u, 1u, 3u, 2u) ==
              CJGUI_INTERNAL_RENDERER_OK,
          "p2_begin_invalidates_p1");
    check(session->preparationActive && session->preparationId == 202u &&
              session->candidate.valid && session->candidate.projectionVersion == 3u &&
              session->candidate.nodeCount == 2u &&
              strcmp(slot_value(&session->candidate, 0u), "v2-ready") == 0,
          "p2_configure_merges_pending");

    // Every P1 operation is refused as stale, by name.
    check(probe_prepare(session, 201u, 1u, 501u, "v2-stale") == CJGUI_INTERNAL_RENDERER_SCENE_STALE,
          "p1_prepare_refused_stale");
    {
        uint32_t ready = 7u;
        check(cjgui_internal_renderer_advance_composable_preparation(session->token, 201u, UINT64_MAX, &ready) ==
                  CJGUI_INTERNAL_RENDERER_SCENE_STALE && ready == 7u,
              "p1_advance_refused_stale");
    }
    check(cjgui_internal_renderer_promote_composable_preparation(session->token, 201u) ==
              CJGUI_INTERNAL_RENDERER_SCENE_STALE,
          "p1_promote_refused_stale");

    // The stale refusal touched nothing: accepted remains v1 with its content.
    check(session->accepted.valid && session->accepted.projectionVersion == 1u &&
              strcmp(slot_value(&session->accepted, 0u), "v1-body-a") == 0 &&
              strcmp(slot_value(&session->accepted, 1u), "v1-body-b") == 0,
          "accepted_scene_retained_after_stale");

    // The fresh ticket completes the same route and becomes the new accepted
    // scene; the untouched index still carries the previous generation (COW).
    check(probe_prepare(session, 202u, 0u, 500u, "v3-final") == CJGUI_INTERNAL_RENDERER_OK,
          "p2_prepare");
    {
        uint32_t ready = 0u;
        check(cjgui_internal_renderer_advance_composable_preparation(session->token, 202u, UINT64_MAX, &ready) ==
                  CJGUI_INTERNAL_RENDERER_OK && ready == 1u,
              "p2_advance_ready");
    }
    check(cjgui_internal_renderer_promote_composable_preparation(session->token, 202u) ==
              CJGUI_INTERNAL_RENDERER_OK,
          "p2_promote");
    check(session->accepted.projectionVersion == 1u &&
              strcmp(slot_value(&session->accepted, 0u), "v1-body-a") == 0,
          "p2_promote_keeps_accepted_scene");
    check(probe_prepare(session, 201u, 1u, 501u, "v2-late-write") == CJGUI_INTERNAL_RENDERER_SCENE_STALE,
          "p1_prepare_refused_during_p2_draw_admission");
    check(cjgui_internal_renderer_present_composable_scene(token, NULL) == CJGUI_INTERNAL_RENDERER_OK,
          "p2_present");
    check(session->accepted.valid && session->accepted.projectionVersion == 3u &&
              strcmp(slot_value(&session->accepted, 0u), "v3-final") == 0 &&
              strcmp(slot_value(&session->accepted, 1u), "v1-body-b") == 0,
          "p2_accepted_content");
    // The retired ticket stays retired even after the new one presented.
    check(cjgui_internal_renderer_promote_composable_preparation(session->token, 201u) ==
              CJGUI_INTERNAL_RENDERER_SCENE_STALE,
          "p1_promote_refused_after_p2_present");

    check(cjgui_internal_renderer_destroy(token) == CJGUI_INTERNAL_RENDERER_OK, "close_window");
    printf("HARNESS RESULT %s failures=%d\n", failures == 0 ? "PASS" : "FAIL", failures);
    return failures == 0 ? 0 : 1;
}
