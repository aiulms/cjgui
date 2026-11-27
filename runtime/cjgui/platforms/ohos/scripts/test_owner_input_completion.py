#!/usr/bin/env python3
"""Discriminating checks for exact owner input-ticket completion.

The legacy header is a frozen copy of the au5 source. It demonstrates the
body-prefix inference; the current header must expose no such API and exact
ticket completion must remain owner-local.
"""
import argparse
import pathlib
import shutil
import subprocess
import tempfile

CXX = shutil.which("clang++") or shutil.which("c++") or "clang++"

LEGACY = r'''
#include "cjgui_ohos_edit_ticket.h"
#include <cassert>
#include <iostream>

static CjguiOhosEditTicket mk(const std::u16string &before, const std::u16string &after,
    uint32_t start, uint32_t end, uint64_t owner) {
    CjguiOhosEditTicket t;
    t.key.app = 1; t.key.session = 1; t.key.context = 1; t.key.edit = 1; t.key.mount = 1;
    t.focusGeneration = owner; t.ownerBinding = owner; t.acceptedBinding = owner;
    t.node = 1; t.resource = 1; t.kind = 1; t.field = "title"; t.projection = 1;
    t.before = before; t.after = after; t.start = start; t.end = end;
    t.afterStart = start; t.afterEnd = after.size() - (before.size() - end);
    t.inserted = after.substr(t.afterStart, t.afterEnd - t.afterStart);
    return t;
}

int main() {
    {
        CjguiOhosEditTickets t;
        auto a = t.admit(mk(u"abc", u"ab", 2, 3, 1));
        assert(a);
        size_t n = t.completePublished(u"abc");
        std::cout << "legacy delete-prefix completed=" << n
                  << " terminal=" << t.terminalResult(a->id) << "\n";
        assert(n == 1 && t.terminalResult(a->id) == 1);
    }
    {
        CjguiOhosEditTickets t;
        auto a = t.admit(mk(u"ax", u"ax", 0, 0, 1));
        auto b = t.admit(mk(u"ax", u"ax", 0, 0, 2));
        assert(a && b);
        size_t n = t.completePublished(u"ax");
        std::cout << "legacy cross-owner completed=" << n << " terminals="
                  << t.terminalResult(a->id) << "," << t.terminalResult(b->id) << "\n";
        assert(n == 2 && t.terminalResult(a->id) == 1 && t.terminalResult(b->id) == 1);
    }
    {
        CjguiOhosEditTickets t;
        auto a = t.admit(mk(u"a", u"", 0, 1, 1));
        assert(a);
        size_t n = t.completePublished(u"");
        std::cout << "legacy delete-to-empty completed=" << n
                  << " terminal=" << t.terminalResult(a->id) << "\n";
        assert(n == 0 && t.terminalResult(a->id) == 0);
    }
    {
        CjguiOhosEditTickets t;
        auto a = t.admit(mk(u"a", u"ac", 1, 1, 1));
        assert(a);
        assert(t.completePublished(u"ac") == 1);
        bool typed = t.complete(a->id, true, 7, 2, "typed");
        std::cout << "legacy typed-after-guess=" << typed << "\n";
        assert(!typed);
    }
    std::cout << "LEGACY-RED reproduced\n";
    return 0;
}
'''

CURRENT = r'''
#include "cjgui_ohos_edit_ticket.h"
#include <cassert>
#include <iostream>

static CjguiOhosEditTicket mk(const std::u16string &before, const std::u16string &after,
    uint32_t start, uint32_t end, uint64_t owner) {
    CjguiOhosEditTicket t;
    t.key.app = 1; t.key.session = 1; t.key.context = 1; t.key.edit = 1; t.key.mount = 1;
    t.focusGeneration = owner; t.ownerBinding = owner; t.acceptedBinding = owner;
    t.node = 1; t.resource = 1; t.kind = 1; t.field = "title"; t.projection = 1;
    t.before = before; t.after = after; t.start = start; t.end = end;
    t.afterStart = start; t.afterEnd = after.size() - (before.size() - end);
    t.inserted = after.substr(t.afterStart, t.afterEnd - t.afterStart);
    return t;
}

int main() {
    {
        CjguiOhosEditTickets t;
        auto a = t.admit(mk(u"abc", u"ab", 2, 3, 1));
        auto b = t.admit(mk(u"ax", u"ax", 0, 0, 2));
        auto c = t.admit(mk(u"a", u"", 0, 1, 3));
        assert(a && b && c);
        assert(t.complete(a->id, true, 7, 2, "owner-a"));
        assert(t.terminalResult(a->id) == 1);
        assert(t.terminalResult(b->id) == 0);
        assert(t.complete(c->id, true, 8, 3, "owner-c"));
        assert(t.terminalResult(c->id) == 1);
        assert(t.terminalResult(b->id) == 0);
        std::cout << "current exact delete/other-owner terminals="
                  << t.terminalResult(a->id) << "," << t.terminalResult(b->id)
                  << "," << t.terminalResult(c->id) << "\n";
    }
    {
        CjguiOhosEditTickets t;
        auto d = t.admit(mk(u"ax", u"ax", 0, 0, 4));
        assert(d);
        assert(t.complete(d->id, true, 9, 4, "same-value"));
        assert(t.complete(d->id, true, 9, 4, "same-value"));
        assert(!t.complete(d->id, true, 10, 5, "different"));
        std::cout << "current typed duplicate terminal=" << t.terminalResult(d->id) << "\n";
    }
    {
        CjguiOhosEditTickets t;
        for (int i = 0; i < 40; ++i) {
            std::u16string before = u"seed";
            std::u16string after = before + u"x";
            auto t0 = t.admit(mk(before, after, 4, 4, static_cast<uint64_t>(100 + i)));
            assert(t0);
            assert(t.complete(t0->id, true, i, i, "seq"));
            assert(t.terminalResult(t0->id) == 1);
        }
        std::cout << "current 40 sequential terminals accepted\n";
    }
    std::cout << "CURRENT-GREEN\n";
    return 0;
}
'''

def compile_run(include_dirs, source, tag):
    with tempfile.TemporaryDirectory(prefix="owner-ticket-") as td:
        src = pathlib.Path(td) / "test.cpp"
        src.write_text(source)
        exe = pathlib.Path(td) / "test"
        cmd = [CXX, "-std=c++17"]
        for include in include_dirs:
            cmd += ["-I", str(include)]
        cmd += [str(src), "-o", str(exe)]
        built = subprocess.run(cmd, capture_output=True, text=True)
        if built.returncode != 0:
            print(built.stderr)
            raise SystemExit(built.returncode)
        out = subprocess.run([str(exe)], check=True, capture_output=True, text=True).stdout
        print(out.strip())
        return out

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--header", required=True)
    p.add_argument("--legacy-header", required=True)
    p.add_argument("--source-root", required=True)
    a = p.parse_args()
    header = pathlib.Path(a.header).resolve()
    legacy = pathlib.Path(a.legacy_header).resolve()
    root = pathlib.Path(a.source_root).resolve()

    with tempfile.TemporaryDirectory(prefix="owner-legacy-") as td:
        shutil.copy2(legacy, pathlib.Path(td) / "cjgui_ohos_edit_ticket.h")
        compile_run([pathlib.Path(td), header.parent], LEGACY, "legacy")
    compile_run([header.parent], CURRENT, "current")

    current = header.read_text()
    assert "completePublished" not in current
    renderer = (root / "runtime/cjgui/platforms/ohos/host_main/ohos_renderer.cpp").read_text()
    assert "completePublished" not in renderer
    window = (root / "runtime/cjgui/platforms/ohos/main_core/src/composable_ui_window.cj").read_text()
    assert "internalRendererInputTicket" in window
    assert "finishOhosInput(t, decision.accepted" in window
    session = (root / "runtime/cjgui/platforms/ohos/main_core/src/runtime_renderer_session.cj").read_text()
    assert "internalRendererInputOwnerCompletion" in session
    assert "ohos_renderer_input_ticket_fact" in session
    assert "ohos_renderer_complete_owned_input" in session
    print("SOURCE-GUARD exact owner completion wired; body-prefix API absent")

if __name__ == "__main__":
    main()