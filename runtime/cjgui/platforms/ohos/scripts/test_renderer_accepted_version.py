#!/usr/bin/env python3
"""Targeted accepted-base check for the two OHOS scene commit sites.

The C++ harness executes the production assignment statements and the exact
adapter guard. A model Session stands in for the renderer state; this is a
source/behaviour check, not a device run.
"""

from pathlib import Path
import re
import subprocess
import tempfile

PLATFORM = Path(__file__).resolve().parents[1]
RENDERER = PLATFORM / "host_main" / "ohos_renderer.cpp"
ADAPTER = PLATFORM / "host_main" / "ohos_main_core_adapter.inc"


def main() -> int:
    renderer = RENDERER.read_text(encoding="utf-8")
    prepared = "s->acceptedSceneVersion = p.projectionVersion;"
    published = "s->acceptedSceneVersion = projectionVersion;"
    if renderer.count(prepared) != 1 or renderer.count(published) != 1:
        raise SystemExit("expected exactly one acceptedSceneVersion assignment per commit site")
    if "acceptedSceneVersion += 1" in renderer or "acceptedSceneVersion++" in renderer:
        raise SystemExit("independent acceptedSceneVersion increment still present")

    adapter = ADAPTER.read_text(encoding="utf-8")
    match = re.search(
        r"if \(baseSceneVersion != s->acceptedSceneVersion\) \{\s*"
        r"return CJGUI_INTERNAL_RENDERER_SCENE_STALE;\s*\}", adapter)
    if not match:
        raise SystemExit("accepted-base guard not found in adapter")
    guard = match.group(0)

    harness = r'''
#include <cstdint>
#include <cstdio>

#define OK 0
#define CJGUI_INTERNAL_RENDERER_SCENE_STALE 33

struct Session { uint64_t acceptedSceneVersion = 0; };
struct Preparation { uint64_t projectionVersion = 0; };

static int ensureBase(Session *s, uint64_t baseSceneVersion)
{
    ''' + guard + r'''
    return OK;
}

static void commitPrepared(Session *s, const Preparation &p)
{
    ''' + prepared + r'''
}

static void commitPublished(Session *s, uint64_t projectionVersion)
{
    ''' + published + r'''
}

static int failures = 0;
#define CHECK(v) do { if (!(v)) { std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #v); ++failures; } } while (0)

int main()
{
    Session s;
    s.acceptedSceneVersion = 23;
    Preparation p; p.projectionVersion = 23;

    // Positive control: a repaint commit that reuses projection 23 must leave
    // the next preparation base at 23, and it must remain valid after a second
    // repaint commit.
    commitPrepared(&s, p);
    CHECK(s.acceptedSceneVersion == 23);
    CHECK(ensureBase(&s, 23) == OK);
    commitPrepared(&s, p);
    CHECK(s.acceptedSceneVersion == 23);
    CHECK(ensureBase(&s, 23) == OK);

    // The first (prepared) and second (published) commit sites use the same
    // base contract.
    commitPublished(&s, 24);
    CHECK(s.acceptedSceneVersion == 24);
    CHECK(ensureBase(&s, 24) == OK);

    // A genuinely wrong base is still rejected, never silently rebased.
    CHECK(ensureBase(&s, 23) == CJGUI_INTERNAL_RENDERER_SCENE_STALE);
    CHECK(ensureBase(&s, 25) == CJGUI_INTERNAL_RENDERER_SCENE_STALE);

    if (failures) return 1;
    std::puts("PASS accepted base: same-projection repaint keeps projectionVersion; "
              "both commit sites agree; wrong base returns SCENE_STALE");
    return 0;
}
'''

    with tempfile.TemporaryDirectory(prefix="cjgui-accepted-base-") as tmp:
        root = Path(tmp)
        (root / "main.cpp").write_text(harness, encoding="utf-8")
        subprocess.run(["clang++", "-std=c++17", str(root / "main.cpp"),
                        "-o", str(root / "check")], check=True)
        return subprocess.run([str(root / "check")]).returncode


if __name__ == "__main__":
    raise SystemExit(main())