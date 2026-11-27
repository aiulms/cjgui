#!/usr/bin/env python3
"""Native lifecycle tests for admitted input across focus acquisition.

The production acquireEditingGestureFocusLocked body is extracted verbatim
from host_main. The ticket registry, focus authority and their predicates are
production headers; the Session shim only supplies the members that body reads.
"""

from pathlib import Path
import subprocess
import tempfile


PLATFORM = Path(__file__).resolve().parents[1]
SOURCE = PLATFORM / "host_main" / "ohos_renderer.cpp"
HEADERS = PLATFORM / "host_main"


def function(source: str, signature: str) -> str:
    if source.count(signature) != 1:
        raise ValueError(f"expected exactly one production definition: {signature}")
    start = source.index(signature)
    opening = source.index("{", start)
    depth = 0
    for offset in range(opening, len(source)):
        if source[offset] == "{":
            depth += 1
        elif source[offset] == "}":
            depth -= 1
            if depth == 0:
                return source[start:offset + 1]
    raise ValueError(f"incomplete production function: {signature}")


def harness() -> str:
    source = SOURCE.read_text(encoding="utf-8")
    acquire = function(source,
        "static bool acquireEditingGestureFocusLocked(Session &s, const SceneNode &node)")
    return r'''
#include "cjgui_ohos_focus_authority.h"
#include "cjgui_ohos_edit_ticket.h"
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <string>

#define RLOGW(...) ((void)0)

struct SceneNode {
    struct Pod {
        uint64_t nodeId = 0;
        int64_t resourceId = 0;
        uint32_t nodeKind = 0;
        uint64_t acceptedBindingEpoch = 0;
        uint64_t projectionVersion = 0;
    } pod;
    std::string semanticId;
};

struct Session {
    struct TouchGesture {
        bool active = false, hasTarget = false;
        uint64_t targetNodeId = 0;
        int64_t targetResourceId = 0;
        uint32_t targetNodeKind = 0;
        uint64_t targetBindingEpoch = 0;
        std::string targetSemanticId;
        uint64_t focusGeneration = 0;
    };
    struct RetiringFocusSnapshot {
        int64_t contextId = 0;
        uint64_t generation = 0;
        CjguiOhosProxyKey mount;
        bool valid = false;
    };
    CjguiOhosFocusAuthority focusAuthority;
    CjguiOhosEditTickets inputTickets;
    TouchGesture gesture;
    bool editing = false, editingContextLive = false, editorRetired = false;
    int64_t editingContextId = 7;
    int64_t editingNodeId = 0, editingResourceId = 0;
    uint32_t editingNodeKind = 0;
    std::string editingFieldName;
    uint64_t editingAcceptedBindingEpoch = 0, ownedTextSessionBindingEpoch = 0;
    int64_t editingMirrorOwnerVersion = 0;
    RetiringFocusSnapshot retiringFocusSnapshot;
};

static int64_t proxyRestoreNowMs() { return 1000; }
static constexpr int64_t kProxyRestoreDeadlineMs = 2500;

''' + acquire + r'''

static int failures = 0;
#define CHECK(value) do { if (!(value)) { \
    std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #value); ++failures; } } while (0)

static SceneNode node(uint64_t id, int64_t resource, uint32_t kind, uint64_t binding,
    const char *field)
{
    SceneNode value;
    value.pod.nodeId = id; value.pod.resourceId = resource; value.pod.nodeKind = kind;
    value.pod.acceptedBindingEpoch = binding; value.pod.projectionVersion = 3;
    value.semanticId = field;
    return value;
}

static void target(Session &s, const SceneNode &value)
{
    s.gesture.active = true; s.gesture.hasTarget = true;
    s.gesture.targetNodeId = value.pod.nodeId;
    s.gesture.targetResourceId = value.pod.resourceId;
    s.gesture.targetNodeKind = value.pod.nodeKind;
    s.gesture.targetBindingEpoch = value.pod.acceptedBindingEpoch;
    s.gesture.targetSemanticId = value.semanticId;
    s.gesture.focusGeneration = 0;
}

static CjguiOhosEditTickets::Ticket admit(Session &s, const CjguiOhosProxyKey &key,
    uint64_t focus, const SceneNode &value, uint64_t binding)
{
    CjguiOhosEditTicket origin;
    origin.key = key; origin.focusGeneration = focus;
    origin.node = value.pod.nodeId; origin.resource = value.pod.resourceId;
    origin.kind = value.pod.nodeKind; origin.acceptedBinding = value.pod.acceptedBindingEpoch;
    origin.ownerBinding = binding; origin.field = value.semanticId;
    origin.before = u"ab"; origin.after = u"aXb"; origin.inserted = u"X";
    origin.start = 1; origin.end = 1; origin.afterStart = 1; origin.afterEnd = 2;
    origin.sourceBasis = "1,2,0,0,0,0,7,8,0,0,0,0";
    return s.inputTickets.admit(std::move(origin));
}

int main()
{
    // 1) Live editor with an admitted but unpublished ticket: a cross-field
    // acquisition refuses explicitly instead of dropping the ticket. Once the
    // original owner terminal is consumed, the same acquisition succeeds and
    // the new focus can admit and finish its own input.
    {
        Session s;
        s.focusAuthority.foreground = true;
        const auto oldNode = node(100, 10, 1, 5, "body");
        const auto newNode = node(101, 11, 1, 6, "title");
        const CjguiOhosProxyKey oldKey{1, 2, 3, 4, 7};
        CHECK(s.focusAuthority.issue(oldNode.pod.nodeId, oldNode.pod.resourceId,
            oldNode.pod.nodeKind, oldNode.pod.acceptedBindingEpoch, oldNode.semanticId) == 1);
        CHECK(s.focusAuthority.bind(oldKey));
        s.editing = true; s.editingContextLive = true; s.editorRetired = false;
        s.editingNodeId = oldNode.pod.nodeId; s.editingResourceId = oldNode.pod.resourceId;
        s.editingNodeKind = oldNode.pod.nodeKind; s.editingFieldName = oldNode.semanticId;
        s.editingAcceptedBindingEpoch = oldNode.pod.acceptedBindingEpoch;
        s.ownedTextSessionBindingEpoch = 21; s.editingMirrorOwnerVersion = 0;
        const auto ticket = admit(s, oldKey, 1, oldNode, 21);
        CHECK(ticket != nullptr);
        const uint64_t id = ticket->id;
        CHECK(s.inputTickets.unpublishedPrefix(oldKey, 1, 0).size() == 1);

        target(s, newNode);
        CHECK(!acquireEditingGestureFocusLocked(s, newNode)); // explicit refusal
        CHECK(s.focusAuthority.generation == 1);
        CHECK(s.inputTickets.terminalResult(id) == 0);
        CHECK(s.inputTickets.pendingCount() == 1);

        // The original responsibility is still consumable exactly once.
        CHECK(s.inputTickets.complete(id, true, 2, 0, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(s.inputTickets.terminalResult(id) == 1);
        CHECK(!s.inputTickets.complete(id, false));
        CHECK(!s.inputTickets.complete(id, true, 3, 0, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(s.inputTickets.acceptedForBody(21, 2, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(!s.inputTickets.acceptedForBody(22, 2, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(s.inputTickets.unpublishedPrefix(oldKey, 1, 2).empty());
        s.editingMirrorOwnerVersion = 2;

        // Retry: no pending prefix, so the new focus is acquired and mounted.
        CHECK(acquireEditingGestureFocusLocked(s, newNode));
        CHECK(s.focusAuthority.generation == 2);
        const CjguiOhosProxyKey newKey{1, 2, 8, 9, 12};
        CHECK(s.focusAuthority.bind(newKey));
        CHECK(s.focusAuthority.permits(newKey, 2));
        s.editing = true; s.editingContextLive = true; s.editorRetired = false;
        s.editingNodeId = newNode.pod.nodeId; s.editingResourceId = newNode.pod.resourceId;
        s.editingNodeKind = newNode.pod.nodeKind; s.editingFieldName = newNode.semanticId;
        s.editingAcceptedBindingEpoch = newNode.pod.acceptedBindingEpoch;
        s.ownedTextSessionBindingEpoch = 22;
        const auto next = admit(s, newKey, 2, newNode, 22);
        CHECK(next != nullptr);
        CHECK(s.inputTickets.complete(next->id, true, 1, 0, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(s.inputTickets.terminalResult(next->id) == 1);
    }

    // 2) Retired editor: its admitted ticket is not carried into the new
    // transfer, but it keeps its original owner binding and can still receive
    // exactly one explicit terminal; nothing is written to the new owner.
    {
        Session s;
        s.focusAuthority.foreground = true;
        const auto oldNode = node(200, 20, 1, 7, "body");
        const auto newNode = node(201, 21, 1, 8, "title");
        const CjguiOhosProxyKey oldKey{4, 5, 6, 7, 8};
        CHECK(s.focusAuthority.issue(oldNode.pod.nodeId, oldNode.pod.resourceId,
            oldNode.pod.nodeKind, oldNode.pod.acceptedBindingEpoch, oldNode.semanticId) == 1);
        CHECK(s.focusAuthority.bind(oldKey));
        s.editing = true; s.editingContextLive = false; s.editorRetired = true;
        s.editingNodeId = oldNode.pod.nodeId; s.editingResourceId = oldNode.pod.resourceId;
        s.editingNodeKind = oldNode.pod.nodeKind; s.editingFieldName = oldNode.semanticId;
        s.editingAcceptedBindingEpoch = oldNode.pod.acceptedBindingEpoch;
        s.ownedTextSessionBindingEpoch = 31; s.editingMirrorOwnerVersion = 0;
        const auto ticket = admit(s, oldKey, 1, oldNode, 31);
        CHECK(ticket != nullptr);

        target(s, newNode);
        CHECK(acquireEditingGestureFocusLocked(s, newNode));
        CHECK(s.focusAuthority.generation == 2);
        CHECK(!s.focusAuthority.permitsTransferredInput(oldKey, 1, ticket->id, 31, 1000));
        CHECK(s.inputTickets.terminalResult(ticket->id) == 0);

        CHECK(s.inputTickets.complete(ticket->id, false));
        CHECK(s.inputTickets.terminalResult(ticket->id) == -1);
        CHECK(!s.inputTickets.complete(ticket->id, true, 1, 0, "1,2,0,0,0,0,7,8,0,0,0,0"));
        CHECK(!s.inputTickets.acceptedForBody(31, 1, "1,2,0,0,0,0,7,8,0,0,0,0"));

        const CjguiOhosProxyKey newKey{4, 5, 10, 11, 13};
        CHECK(s.focusAuthority.bind(newKey));
        CHECK(s.focusAuthority.permits(newKey, 2));
    }

    if (failures) return 1;
    std::puts("PASS admitted input: live prefix refuses until terminal, retired "
              "ticket keeps its owner and gets one explicit terminal, new focus continues");
    return 0;
}
'''


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="cjgui-admitted-input-") as tmp:
        root = Path(tmp)
        (root / "actual.cpp").write_text(harness(), encoding="utf-8")
        subprocess.run([
            "clang++", "-std=c++17", "-I" + str(HEADERS),
            str(root / "actual.cpp"), "-o", str(root / "actual")
        ], check=True)
        return subprocess.run([str(root / "actual")]).returncode


if __name__ == "__main__":
    raise SystemExit(main())