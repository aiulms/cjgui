#!/usr/bin/env python3
"""Native ordering tests for retiring an editing end across a newer focus.

The settle/push bodies are extracted verbatim from the production renderer.
The Session shim only supplies the fields those bodies touch; the focus
authority and its reservation/transfer predicates are production headers.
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
    push = function(source,
        "static void pushPendingEndCapturedLocked(Session &s, int64_t contextId, const std::string &fieldName,")
    settle = function(source,
        "static void settleRetiredEndLocked(Session &s, const Session::PendingEnd &end,")
    return r'''
#include "cjgui_ohos_focus_authority.h"
#include <cstdint>
#include <cstdio>
#include <deque>
#include <string>
#include <utility>
#include <vector>

struct Session {
    CjguiOhosFocusAuthority focusAuthority;
    bool focusNotifyPending = false;
    bool reconcileNotifyPending = false;
    bool editingContextLive = false;
    struct PendingEnd {
        int64_t contextId = 0;
        std::string fieldName;
        bool settleOnDelivery = false;
        uint64_t generation = 0;
        CjguiOhosProxyKey mount;
    };
    std::deque<PendingEnd> pendingEnds;
};

''' + push + "\n\n" + settle + r'''

static int failures = 0;
#define CHECK(value) do { if (!(value)) { \
    std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #value); ++failures; } } while (0)

int main()
{
    // 1) An end retired at generation 1 is delivered after generation 2 was
    // issued on the same live target (so the mount is inherited). Only the
    // retired mount key is dropped; the new reservation, pending notifications
    // and the admitted-input transfer remain usable.
    {
        Session s;
        s.focusAuthority.foreground = true;
        CHECK(s.focusAuthority.issue(100, 10, 1, 5, "body") == 1);
        const CjguiOhosProxyKey old{1, 2, 3, 4, 7};
        CHECK(s.focusAuthority.bind(old));
        pushPendingEndCapturedLocked(s, 7, "body", false,
            s.focusAuthority.generation, s.focusAuthority.mounted);
        CHECK(s.pendingEnds.size() == 1);
        CHECK(s.pendingEnds.front().generation == 1);
        CHECK(s.pendingEnds.front().mount == old);

        // Same live target: issue() keeps the previous mount.
        CHECK(s.focusAuthority.issue(100, 10, 1, 5, "body") == 2);
        CHECK(s.focusAuthority.generation == 2);
        CHECK(s.focusAuthority.mounted == old);
        // Freezing by value: the queued end did not follow the live generation.
        CHECK(s.pendingEnds.front().generation == 1);

        const CjguiOhosProxyKey reserved{1, 2, 3, 8, 9};
        s.focusAuthority.reservedProxy = reserved;
        s.focusNotifyPending = true;
        s.reconcileNotifyPending = true;
        s.focusAuthority.transfer.operation = 42;
        s.focusAuthority.transfer.generation = 2;
        s.focusAuthority.transfer.old = old;
        s.focusAuthority.transfer.registered = true;
        s.focusAuthority.transfer.targetContext = 9;
        s.focusAuthority.transfer.targetEdit = 8;
        s.focusAuthority.transfer.inputPrefix = {11, 12};
        s.focusAuthority.transfer.inputGenerations = {2, 2};
        s.focusAuthority.transfer.inputGeneration = 2;
        s.focusAuthority.transfer.inputDeadline = 500;
        s.focusAuthority.transfer.ownerBinding = 21;

        const Session::PendingEnd end = s.pendingEnds.front();
        s.pendingEnds.pop_front();
        settleRetiredEndLocked(s, end, false);

        CHECK(!s.focusAuthority.mounted.valid());
        CHECK(s.focusAuthority.reservedProxy == reserved);
        CHECK(s.focusNotifyPending);
        CHECK(s.reconcileNotifyPending);
        CHECK(s.focusAuthority.transfer.inputPrefix.size() == 2);
        CHECK(s.focusAuthority.permitsTransferredInput(old, 2, 11, 21, 100));
        CHECK(s.focusAuthority.retiredTerminal(old, 2));
        // The new generation can still mount its reserved proxy and publish.
        CHECK(s.focusAuthority.bind(reserved));
        CHECK(s.focusAuthority.permits(reserved, 2));
    }

    // 2) No replacement focus: the exact retired generation is revoked once,
    // and its own pending notifications are cleared.
    {
        Session s;
        s.focusAuthority.foreground = true;
        CHECK(s.focusAuthority.issue(100, 10, 1, 5, "body") == 1);
        const CjguiOhosProxyKey old{1, 2, 3, 4, 7};
        CHECK(s.focusAuthority.bind(old));
        s.focusNotifyPending = true;
        s.reconcileNotifyPending = true;
        pushPendingEndCapturedLocked(s, 7, "body", true,
            s.focusAuthority.generation, s.focusAuthority.mounted);
        const Session::PendingEnd end = s.pendingEnds.front();
        s.pendingEnds.pop_front();
        settleRetiredEndLocked(s, end, true);
        CHECK(!s.focusAuthority.eligible(1));
        CHECK(!s.focusNotifyPending);
        CHECK(!s.reconcileNotifyPending);
    }

    // 3) A newer focus with a different mount is untouched by an older end.
    {
        Session s;
        s.focusAuthority.foreground = true;
        CHECK(s.focusAuthority.issue(100, 10, 1, 5, "body") == 1);
        const CjguiOhosProxyKey old{1, 2, 3, 4, 7};
        CHECK(s.focusAuthority.bind(old));
        pushPendingEndCapturedLocked(s, 7, "body", false,
            s.focusAuthority.generation, s.focusAuthority.mounted);
        CHECK(s.focusAuthority.issue(200, 20, 1, 6, "title") == 2);
        const CjguiOhosProxyKey fresh{1, 2, 3, 10, 11};
        CHECK(s.focusAuthority.bind(fresh));
        const Session::PendingEnd end = s.pendingEnds.front();
        s.pendingEnds.pop_front();
        settleRetiredEndLocked(s, end, false);
        CHECK(s.focusAuthority.mounted == fresh);
        CHECK(s.focusAuthority.permits(fresh, 2));
    }

    if (failures) return 1;
    std::puts("PASS end identity: frozen at retirement, retired mount only, "
              "new reservation/notifications/input transfer retained");
    return 0;
}
'''


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="cjgui-end-generation-") as tmp:
        root = Path(tmp)
        (root / "actual.cpp").write_text(harness(), encoding="utf-8")
        subprocess.run([
            "clang++", "-std=c++17", "-I" + str(HEADERS),
            str(root / "actual.cpp"), "-o", str(root / "actual")
        ], check=True)
        return subprocess.run([str(root / "actual")]).returncode


if __name__ == "__main__":
    raise SystemExit(main())