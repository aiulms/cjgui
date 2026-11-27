#!/usr/bin/env python3
"""Drive real single-line X11 geometry against exact public owner values."""
from argparse import ArgumentParser
from dataclasses import asdict
from pathlib import Path
import os
import re
import shutil
import sys

from mixed_workspace_run import X11, MixedWorkspace, eventually, make_document
from prototype_workspace_run import Workspace


LONG = "START 中文 𠀋 " + "long segment-中𠀋 " * 19 + "VISIBLETAIL99"
VISUAL = re.compile(
    r"^CJGUI_LINUX_SINGLELINE node=(\d+) caret16=(\d+) anchor16=(\d+) "
    r"x=([\d.]+) y=([\d.]+) h=([\d.]+) viewport=([\d.]+):([\d.]+) offset=([\d.]+) bytes=(\d+)$",
    re.M,
)


def utf16(value):
    return len(value.encode("utf-16-le")) // 2


def latest_visual(host, node, focus, start=0, anchor=None):
    def read():
        matches = [match for match in VISUAL.finditer(host.log.read_text()[start:])
                   if int(match[1]) == node and int(match[2]) == focus]
        return matches[-1] if matches else None

    match = eventually(read, f"native painted node={node} focus16={focus}")
    node, focus, actual_anchor, x, y, h, left, right, offset, size = match.groups()
    assert float(left) <= float(x) < float(right) and float(h) > 0.0, match[0]
    if anchor is not None:
        assert int(actual_anchor) == anchor, match[0]
    return {"node": int(node), "focus": int(focus), "anchor": int(actual_anchor), "x": float(x),
            "y": float(y), "h": float(h), "left": float(left), "right": float(right),
            "offset": float(offset), "bytes": int(size)}


def form(args, x11):
    project = args.evidence / "Caret project"
    shutil.copytree(args.app / "prototype-templates/workspace", project)
    host = Workspace(x11, args.app, project, "caret")
    targets = host.catalog()
    detail, same, separate = (targets[k] for k in ("detail", "shared", "separate"))
    a, a_same, b = (item[3] for item in (detail, same, separate))
    host.arrange(detail[0], 0, 0, 620, 580)
    host.arrange(same[0], 650, 0, 620, 580)
    host.focus(detail[0])
    body = host.click_instance(detail, field="body")
    sibling = host.field(b, "body")

    def checkpoint(name, expect, focus, anchor=None, start=0, positive_offset=False):
        field = eventually(lambda: (value := host.field(a, "body")).draft == expect and value,
                           f"owner bytes at {name}")
        visual = latest_visual(host, body.node_id, focus, start, anchor)
        assert visual["bytes"] == len(expect.encode()), visual
        if positive_offset:
            assert visual["offset"] > 0.0
        interaction = host.interaction(detail[2])
        assert interaction.value("WINDOW_FOCUS") == (body.semantic_id,), interaction.raw
        host.record(name, {"owner": asdict(field), "paint": visual, "interaction": interaction.raw})
        host.screenshot(detail[0], name)
        return visual

    host.invoke("EDIT_DRAFT_TEXT", target=a_same, field="body", text=LONG)
    eventually(lambda: host.field(a, "body").draft == LONG, "public edit arrived")
    assert host.interaction(detail[2]).value("WINDOW_FOCUS") == (body.semantic_id,)
    host.key("End")
    host.type("X")
    long = LONG + "X"
    tail = checkpoint("end-typed", long, utf16(long), positive_offset=True)
    start = len(host.log.read_text())
    host.key("Home")
    head = checkpoint("home", long, 0, start=start)
    assert head["offset"] == 0
    host.key("End")
    host.key("shift+Left")
    host.key("shift+Left")
    checkpoint("extend", long, utf16(long) - 2, anchor=utf16(long), positive_offset=True)
    host.key("shift+Right")
    checkpoint("shrink", long, utf16(long) - 1, anchor=utf16(long), positive_offset=True)
    host.key("shift+Left")
    host.type("Z")
    long = LONG[:-1] + "Z"
    checkpoint("replace", long, utf16(long), positive_offset=True)
    start = len(host.log.read_text())
    host.arrange(detail[0], 0, 0, 460, 530)
    narrowed = checkpoint("narrow", long, utf16(long), start=start, positive_offset=True)
    assert narrowed["right"] < tail["right"]
    root_x, root_y = map(int, x11.find(detail[0]).group(2, 3))
    host.key("Left")
    previous = checkpoint("left", long, utf16(long) - 1, positive_offset=True)
    start = len(host.log.read_text())
    x11.native("xutil", "click", round(root_x + previous["x"]), round(root_y + previous["y"] + previous["h"] / 2))
    checkpoint("mouse", long, utf16(long) - 1, start=start, positive_offset=True)
    host.type("Q")
    long = long[:-1] + "Q" + long[-1]
    checkpoint("mouse-insert", long, utf16(long) - 1, positive_offset=True)
    start = len(host.log.read_text())
    host.arrange(detail[0], 0, 0, 620, 580)
    restored = checkpoint("restored", long, utf16(long) - 1, start=start, positive_offset=True)
    assert restored["right"] > narrowed["right"]
    assert host.field(b, "body").draft == sibling.draft
    host.invoke("APPLY_DRAFT", target=a)
    assert host.field(a_same, "body").applied == long
    host.key("End")
    host.type("A")
    checkpoint("before-cancel", long + "A", utf16(long) + 1, positive_offset=True)
    host.click_instance(detail, action="CANCEL_DRAFT")
    assert host.field(a_same, "body").draft == long
    host.click_matching(detail, lambda key: key.endswith("list-row-navigation-1"))
    rebound = eventually(lambda: (can := host.catalog())["detail"][3].target != a.target and can,
                         "detail target rebound")
    new = rebound["detail"]
    b_detail = new[3]
    assert host.field(b_detail, "body").draft == sibling.draft
    new_body = host.click_instance(new, field="body")
    host.key("End")
    visual = latest_visual(host, new_body.node_id, utf16(sibling.draft))
    assert visual["offset"] == 0.0
    host.record("owner-rebind", {"before": a.target, "after": b_detail.target, "paint": visual})
    host.screenshot(detail[0], "owner-rebind")
    for title in (same[0], detail[0]):
        x11.close(x11.find(title)[1])
        eventually(lambda: not x11.find(title), "window closed")
    host.close()


def path_field(args, x11):
    import cjgui_generated_client as operation
    from cjgui_ui_document import read_ui_document

    host = MixedWorkspace(x11, args.app, "path", args.evidence / "Main.cjgui", operation)
    host.click(1901)
    host.click(1903)
    host.line(r"CJGUI_LINUX_SCENE node=424 kind=1 ")
    host.accepted(host.summary, make_document(operation, summary=True), "summary-structure")
    absolute = args.evidence / ("a" * 67) / ("b" * 67) / "long-path.cjgui"
    absolute.parent.mkdir(parents=True)
    occupied = absolute.with_name("long-pathX.cjgui")
    occupied.write_bytes(b"protected baseline")
    x11.native("x11-mixed-peer", "resize", host.window, 600, 480)
    eventually(lambda: x11.find(host.title).group(4, 5) == ("600", "480"), "narrow path window")
    host.wheel("down", 4)
    path, save = host.path_row()
    host.replace(path, str(absolute))
    host.key("End")
    visuals = {"end": latest_visual(host, path, utf16(str(absolute)))}
    assert visuals["end"]["offset"] > 0
    offset = len(host.log.read_text())
    host.key("Home")
    visuals["home"] = latest_visual(host, path, 0, offset)
    assert visuals["home"]["offset"] == 0
    host.key("End")
    for _ in range(len(".cjgui")):
        host.key("Left")
    host.type("X")
    visuals["insert"] = latest_visual(host, path, utf16(str(occupied)) - len(".cjgui"))
    assert visuals["insert"]["offset"] > 0
    host.screenshot("long-path-caret")
    host.click(save)
    host.line(r"^PRESET_UI_DOCUMENT .*applied=false reason=ui_document_save_as_target_exists ")
    assert occupied.read_bytes() == b"protected baseline"
    host.wheel("down", 4)
    path, save = host.path_row()
    host.replace(path, str(absolute))
    host.click(save)
    eventually(absolute.is_file, "saved exact absolute path")
    assert read_ui_document(absolute).structure_document().nodes[1].key == "summary-check"
    host.wheel("down", 4)
    host.screenshot("long-path-saved")
    host.record("positions", visuals)
    host.close()


def run(args):
    args.evidence.mkdir(mode=0o700)
    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    os.environ["XAUTHORITY"] = x11.env["XAUTHORITY"]
    x11.sdk_env["CJGUI_LINUX_CARET_TRACE"] = "1"
    try:
        x11.start()
        (path_field if args.path_field else form)(args, x11)
    finally:
        x11.cleanup()


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    for name in ("app", "tools", "toolchain", "evidence"):
        parser.add_argument(name, type=lambda path: Path(path).resolve())
    parser.add_argument("--display", type=int, default=96)
    parser.add_argument("--path-field", action="store_true")
    options = parser.parse_args()
    if options.path_field:
        import tomllib
        config = tomllib.loads((options.app / "cjpm.toml").read_text())
        framework = (options.app / config["dependencies"]["cjgui"]["path"]).resolve()
        sys.path.insert(0, str(framework / "shared_operation_core"))
    else:
        sys.path.insert(0, str(options.app / "model-tools"))
    run(options)
