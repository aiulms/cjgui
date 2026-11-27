#!/usr/bin/env python3
"""Exercise the packaged prototype consumer over X11 and its public connection."""
from argparse import ArgumentParser
from ctypes import CDLL, c_char_p, c_int, c_ulong, c_void_p
from dataclasses import asdict
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time

from mixed_workspace_run import MixedWorkspace, SCENE, X11, eventually, make_document


class Workspace:
    def __init__(self, x11, app, project, label):
        from cjgui_generated_client import GeneratedUiSession

        self.x11 = x11
        self.label = label
        x11.sdk_env["CJGUI_LINUX_TEXT_STATS"] = "1"
        self.process, self.log = x11.spawn(
            [app / "run.sh", "run", "--", "--project", project, "--collaboration"],
            label, env=x11.sdk_env, cwd=app)
        pattern = r"^CJGUI_PROTOTYPE_WORKSPACE_DESCRIPTOR (.+/connection\.cjgui)$"
        match = eventually(lambda: re.search(pattern, self.log.read_text(), re.M),
                           "declared windows and descriptor", seconds=25)
        self.descriptor = Path(match[1])
        x11.descriptors.append(self.descriptor)
        self.session = GeneratedUiSession.connect(str(self.descriptor))
        self.client = self.session.client
        self.pid = json.loads(re.search(r"^CJGUI_LINUX_RUN (.*)$", self.log.read_text(), re.M)[1])["pid"]

    def record(self, name, value):
        (self.x11.directory / f"{self.label}-{name}.json").write_text(
            json.dumps(value, ensure_ascii=False, indent=2) + "\n")

    def catalog(self):
        from cjgui_generated_client import GeneratedUiTargetSession

        raw = self.session.ui_targets()
        windows = {item[0] for item in self.client.get_window_targets().values("WINDOW_TARGET")}
        targets = {}
        for line in raw.splitlines():
            match = re.fullmatch(r"TARGET (\S+) (.+)/([^/]+) window=(\S+) region=(\S+) binding=(\d+)", line)
            if not match:
                continue
            token, window_title, _, logical_window, region, generation = match.groups()
            capabilities = self.session.target_capabilities(token)
            identity = re.search(r"^WINDOW_GENERATION (\S+)$", capabilities, re.M)[1]
            assert identity in windows
            targets[region] = (window_title, logical_window, identity,
                               GeneratedUiTargetSession(self.session, token), int(generation))
        return targets

    def field_state(self, target):
        state = self.session.target_form_state(target.target)
        assert state.known and state.consistent and state.owner_resource_id >= 0
        return state

    def field(self, target, field):
        return next(item for item in self.field_state(target).fields if item.field_id == field)

    def invoke(self, action, *, target=None, field=None, text=None, state=None, applied=True):
        from client import SharedOperationArgument

        if target is None:
            args, resources, expected = [], [], None
        else:
            state = state or self.field_state(target)
            args = [SharedOperationArgument.string("region", target.target)]
            if field is not None:
                args += [SharedOperationArgument.string("field", field),
                         SharedOperationArgument.string("text", text)]
            resources, expected = [state.owner_resource_id], state.state_version
        result = self.session.invoke_action(action, resources, args, expected_version=expected)
        assert result.boolean("APPLIED") is applied, result.raw
        return result

    def interaction(self, identity):
        result = self.client.get_window_interaction(identity)
        assert result.kind == "WINDOW_INTERACTION", result.raw
        return result

    def instance(self, target, *, field=None, action=None):
        instances = self.session.target_instances(target.target).instances
        matches = [item for item in instances if
                   (item.field_id == field if field is not None else item.action == action)]
        assert len(matches) == 1, (field, action, matches)
        return matches[0]

    def click_scene_node(self, title, node_id):
        window = eventually(lambda: self.x11.find(title), title)
        root_x, root_y, width, height = map(int, window.groups()[1:])

        def center():
            for match in reversed(list(SCENE.finditer(self.log.read_text(errors="replace")))):
                if int(match[1]) == node_id and match[13] == "1":
                    x, y, w, h = map(int, match.group(3, 4, 5, 6))
                    cx, cy, cw, ch = map(int, match.group(9, 10, 11, 12))
                    left, top = max(x, cx, 0), max(y, cy, 0)
                    right, bottom = min(x + w, cx + cw, width), min(y + h, cy + ch, height)
                    if left < right and top < bottom:
                        return root_x + (left + right) // 2, root_y + (top + bottom) // 2
            return None

        point = eventually(center, f"visible node {node_id}")
        self.x11.native("xutil", "click", *point)

    def click_instance(self, entry, *, field=None, action=None):
        title, _, _, target, _ = entry
        instance = self.instance(target, field=field, action=action)
        assert instance.visible and instance.control_enabled, instance
        self.click_scene_node(title, instance.node_id)
        return instance

    def click_matching(self, entry, semantic):
        title, _, identity, _, _ = entry
        def find():
            response = self.client.get_window_context(identity)
            assert response.kind == "SNAPSHOT", response.raw
            nodes = [int(node[1]) for node in response.values("WINDOW_NODE") if semantic(node[0])]
            assert len(nodes) <= 1, (semantic, nodes)
            return nodes[0] if nodes else None

        self.click_scene_node(title, eventually(find, "semantic control accepted"))

    def arrange(self, title, x, y, width, height):
        window = eventually(lambda: self.x11.find(title), title)
        xlib = CDLL("libX11.so.6")
        xlib.XOpenDisplay.argtypes = [c_char_p]
        xlib.XOpenDisplay.restype = c_void_p
        xlib.XMoveWindow.argtypes = [c_void_p, c_ulong, c_int, c_int]
        xlib.XSync.argtypes = [c_void_p, c_int]
        xlib.XCloseDisplay.argtypes = [c_void_p]
        display = xlib.XOpenDisplay(self.x11.env["DISPLAY"].encode())
        assert display
        try:
            xlib.XMoveWindow(display, int(window[1], 0), x, y)
            xlib.XSync(display, 0)
        finally:
            xlib.XCloseDisplay(display)
        self.x11.native("x11-mixed-peer", "resize", window[1], width, height)
        return eventually(lambda: (current := self.x11.find(title)) and
                          tuple(map(int, current.groups()[1:])) == (x, y, width, height) and current,
                          f"X11 geometry for {title}")

    def key(self, value):
        self.x11.native("xutil", "key", value)

    def type(self, text):
        self.x11.native("xutil", "type", text)

    def focus(self, title):
        self.x11.native("xutil", "focus", self.x11.find(title)[1])

    def screenshot(self, title, name):
        self.x11.native("xutil", "shot", self.x11.find(title)[1],
                        self.x11.directory / f"{self.label}-{name}.ppm")

    def sample(self):
        root = Path(f"/proc/{self.pid}")
        ticks = (root / "stat").read_text().split(") ", 1)[1].split()[11:13]
        rss = re.search(r"^VmRSS:\s+(\d+)", (root / "status").read_text(), re.M)
        return {"monotonic_s": time.monotonic(), "cpu_s": sum(map(int, ticks)) / os.sysconf("SC_CLK_TCK"),
                "rss_kib": int(rss[1]), "fd": len(list((root / "fd").iterdir()))}

    def close(self):
        assert self.process.wait(timeout=12) == 0
        assert not Path(f"/proc/{self.pid}").exists()
        assert not self.descriptor.parent.exists()
        self.record("retired-text-sessions", [line for line in self.log.read_text().splitlines()
                                            if line.startswith("CJGUI_LINUX_TEXT_STATS ")])


def run(args):
    from cjgui_generated_client import GeneratedStructureDocument, GeneratedUiRemoteError
    from cjgui_generated_edit import structure_from_snapshot
    from cjgui_ui_document import read_ui_document

    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    project = args.evidence / "External Workspace"
    shutil.copytree(args.app / "prototype-templates/workspace", project)
    data = project / "data/notes.json"
    notes = json.loads(data.read_text())
    notes["records"].extend({"id": f"extra-{index}", "title": f"Reference {index}", "body": ""}
                            for index in range(24))
    data.write_text(json.dumps(notes, ensure_ascii=False))
    try:
        # Use the private X server's authority with the local Xlib move call.
        os.environ["XAUTHORITY"] = x11.env["XAUTHORITY"]
        x11.start()
        host = Workspace(x11, args.app, project, "workspace")
        catalog = host.catalog()
        host.record("targets", host.session.ui_targets())
        assert set(catalog) == {"navigation", "detail", "shared", "separate"}, catalog
        detail, shared, separate = [catalog[key] for key in ("detail", "shared", "separate")]
        a, same_a, b = [entry[3] for entry in (detail, shared, separate)]
        for target in (a, same_a, b):
            assert target.snapshot().accepted_structure_version > 0
            assert target.capabilities().field("body")
        a0, same0, b0 = [host.field_state(target) for target in (a, same_a, b)]
        assert a0.owner_resource_id == same0.owner_resource_id != b0.owner_resource_id

        host.arrange(detail[0], 0, 0, 600, 560)
        host.arrange(shared[0], 620, 20, 650, 600)
        samples = {"two-before-idle": host.sample()}
        time.sleep(8)
        samples["two-after-idle"] = host.sample()

        host.focus(detail[0])
        control = host.click_instance(detail, field="body")
        host.key("ctrl+a")
        host.type("human draft")
        eventually(lambda: host.field(a, "body").draft == "human draft", "first window human draft")
        assert host.field(same_a, "body").draft == "human draft"
        assert host.field(a, "body").applied != "human draft"
        host.record("human-draft", asdict(host.field_state(a)))

        for draft in ("", "one|two\n𐐷"):
            host.invoke("EDIT_DRAFT_TEXT", target=a, field="body", text=draft)
            assert host.field(a, "body").draft == draft == host.field(same_a, "body").draft
        host.invoke("APPLY_DRAFT", target=same_a)
        assert host.field(a, "body").applied == host.field(same_a, "body").applied == "one|two\n𐐷"
        host.record("special-applied", asdict(host.field_state(a)))

        eventual_focus = lambda: host.interaction(detail[2]).value("WINDOW_FOCUS") == (control.semantic_id,)
        eventually(eventual_focus, "target reads and background change leave control focused")
        host.key("ctrl+a")
        host.type("next draft")
        eventually(lambda: host.field(a, "body").draft == "next draft", "continued keying without refocus")
        eventually(lambda: host.instance(a, action="CANCEL_DRAFT").control_enabled, "accepted cancel enabled")
        host.click_instance(detail, action="CANCEL_DRAFT")
        eventually(lambda: host.field(a, "body").draft == "one|two\n𐐷", "window cancel")

        x11.native("x11-mixed-peer", "wheel", 130, 240, "down", 4)
        def list_offset():
            for row in host.interaction(detail[2]).values("WINDOW_VIEWPORT"):
                if row[0] == "workspace-list-scroll-navigation":
                    return int(row[1].removeprefix("offset="))
            return 0
        scrolled = eventually(list_offset, "library navigation really scrolled")
        host.focus(shared[0])
        host.click_instance(shared, field="body")
        host.key("ctrl+a")
        host.type("other window")
        eventually(lambda: host.field(a, "body").draft == "other window", "second projection edit")
        eventually(lambda: host.instance(same_a, action="APPLY_DRAFT").control_enabled, "accepted apply enabled")
        host.click_instance(shared, action="APPLY_DRAFT")
        eventually(lambda: host.field(a, "body").applied == "other window", "second projection applies")
        assert list_offset() == scrolled
        host.record("scroll-retained", host.interaction(detail[2]).raw)
        assert host.field_state(b).draft_version == b0.draft_version
        assert host.field_state(b).applied_version == b0.applied_version
        host.invoke("EDIT_DRAFT_TEXT", target=b, field="body", text="independent draft")

        host.focus(detail[0])
        anchor = host.click_instance(detail, field="body")
        host.key("End")
        canvases = {item.target: item.snapshot() for item in (a, same_a, b)}
        base = canvases[a.target]
        before = host.interaction(detail[2])
        structure = structure_from_snapshot(base)
        assert structure.lossless
        reordered = GeneratedStructureDocument(
            structure.format_version, structure.compositions,
            (structure.nodes[0], structure.nodes[2], structure.nodes[1], *structure.nodes[3:]))
        submitted = a.submit_document(reordered, base.accepted_structure_version)
        assert submitted.candidate_accepted, submitted
        receipt = a.wait_for_candidate(submitted.ticket(), timeout_ms=12000)
        assert receipt.terminal_state == "ACCEPTED", receipt
        host.record("reorder", asdict(receipt))
        after = host.interaction(detail[2])
        assert before.value("WINDOW_FOCUS") == after.value("WINDOW_FOCUS") == (anchor.semantic_id,)
        assert before.values("WINDOW_SELECTION") == after.values("WINDOW_SELECTION")
        assert host.instance(a, field="body").node_id == anchor.node_id
        for target in (same_a, b):
            assert target.snapshot().structure_text == canvases[target.target].structure_text
        stale = a.submit_document(reordered, base.accepted_structure_version)
        assert stale.reason == "structure_version_conflict", stale
        host.type(" continued")
        eventually(lambda: host.field(a, "body").draft == "other window continued",
                   "same owner and selection after reorder")

        old_window = host.x11.find(detail[0])[1]
        host.x11.close(old_window)
        host.click_matching(detail, lambda value: value == "workspace-window-cancel-close")
        assert host.x11.find(detail[0])
        assert host.field(same_a, "body").draft == "other window continued"
        host.focus(detail[0])
        host.click_instance(detail, field="body")
        host.key("End")
        host.type(" after cancel")
        eventually(lambda: host.field(a, "body").draft == "other window continued after cancel",
                   "real input after close cancellation")
        host.record("cancel-close", host.interaction(detail[2]).raw)

        ui_file = project / "ui/detail.json"
        original = ui_file.read_bytes()
        changed = b"externally replaced bytes\n"
        ui_file.write_bytes(changed)
        refusal = host.invoke("WS_SAVE_UI", applied=False)
        assert "ui_document_save_conflict" in refusal.raw, refusal.raw
        assert ui_file.read_bytes() == changed
        host.record("external-conflict", refusal.raw)
        ui_file.write_bytes(original)
        host.invoke("WS_SAVE_UI")
        assert [node.key for node in read_ui_document(ui_file).structure_document().nodes][:3] == [
            reordered.nodes[index].key for index in range(3)]
        host.invoke("WS_SAVE_SESSION")
        assert (project / "session.json").is_file()

        closed_window = host.x11.find(shared[0])[1]
        host.x11.native("x11-mixed-peer", "destroy", closed_window)
        eventually(lambda: len(host.catalog()) == 2, "forced destroy retired this window's regions")
        samples["one"] = host.sample()
        assert host.client.get_window_progress(shared[2]).value("ERROR")[0] == "unknown_window_target"
        for target in (same_a, b):
            try:
                target.snapshot()
            except GeneratedUiRemoteError as error:
                assert error.code == "unknown_target", error
            else:
                raise AssertionError("closed region still accepted a read")
        host.focus(detail[0])
        host.click_instance(detail, field="body")
        host.key("End")
        host.type(" alive")
        eventually(lambda: host.field(a, "body").draft.endswith(" alive"), "surviving physical window")
        host.invoke("APPLY_DRAFT", target=a)
        reopen = next(item.name for item in host.session.action_signatures()
                      if item.name.startswith("WORKSPACE_REOPEN_") and
                      item.name.endswith(shared[1].upper()))
        host.invoke(reopen)
        new_targets = eventually(lambda: (now if len(now := host.catalog()) == 4 else None),
                                 "reopened window and regions", seconds=16)
        reopened = new_targets["shared"]
        new_a = reopened[3]
        eventually(lambda: new_a.snapshot().accepted_structure_version > 0, "reopened structure accepted")
        assert new_a.snapshot().accepted_structure_version == canvases[same_a.target].accepted_structure_version
        assert reopened[2] != shared[2] and new_a.target != same_a.target
        assert host.field(new_a, "body").applied.endswith(" alive")
        assert host.invoke("APPLY_DRAFT", target=same_a, state=host.field_state(new_a),
                           applied=False).value("REASON") == ("unknown_target",)
        samples["reopened"] = host.sample()

        host.arrange(reopened[0], 620, 20, 650, 600)
        old = host.catalog()
        host.focus(detail[0])
        x11.native("x11-mixed-peer", "wheel", 130, 240, "up", 15)
        host.click_matching(detail, lambda value: value.endswith("list-row-navigation-1"))
        rebound = eventually(lambda: (now if (now := host.catalog())["detail"][3].target != a.target else None),
                             "changing selected owner retires affected binding")
        assert {key for key in old if old[key][3].target != rebound[key][3].target} == {"navigation", "detail"}
        b_target = rebound["detail"][3]
        assert host.field_state(b_target).owner_resource_id == b0.owner_resource_id
        assert host.field(b_target, "body").draft == "independent draft"
        assert host.invoke("APPLY_DRAFT", target=a, state=host.field_state(b_target),
                           applied=False).value("REASON") == ("unknown_target",)
        host.invoke("APPLY_DRAFT", target=b_target)
        host.invoke("WS_SAVE_SESSION")
        host.record("rebound", host.session.ui_targets())

        samples["before-edit-load"] = host.sample()
        for index in range(12):
            host.invoke("EDIT_DRAFT_TEXT", target=b_target, field="body", text=f"load {index}")
            assert host.field(b_target, "body").draft == f"load {index}"
        samples["after-edit-load"] = host.sample()
        saved_b = host.field(b_target, "body").applied
        saved_b_draft = host.field(b_target, "body").draft
        assert saved_b_draft == "load 11" and saved_b_draft != saved_b
        host.invoke("WS_SAVE_SESSION")
        time.sleep(3)
        samples["settled"] = host.sample()
        host.record("resource-samples", samples)

        host.screenshot(detail[0], "library")
        host.screenshot(reopened[0], "review")
        def close_dirty(title):
            window = x11.find(title)[1]
            x11.close(window)
            identity = next(entry[2] for entry in host.catalog().values() if entry[0] == title)
            eventually(lambda: any(node[0] == "workspace-window-cancel-close" for node in
                                   host.client.get_window_context(identity).values("WINDOW_NODE")),
                       "first close protects the pending draft")
            x11.close(window)

        close_dirty(reopened[0])
        eventually(lambda: not host.x11.find(reopened[0]), "ordinary sibling close")
        assert host.field(b_target, "body").draft == saved_b_draft
        close_dirty(detail[0])
        host.close()

        restored = Workspace(x11, args.app, project, "restored")
        new = restored.catalog()
        restored_b = new["detail"][3]
        assert restored_b.target != b_target.target
        persisted = restored.field(restored_b, "body")
        assert persisted.applied == saved_b and persisted.draft == saved_b_draft
        assert restored.field_state(restored_b).owner_resource_id == b0.owner_resource_id
        assert restored.field(new["shared"][3], "body").applied == "other window continued after cancel alive"
        assert tuple(node.key for node in structure_from_snapshot(restored_b.snapshot()).nodes) == tuple(
            node.key for node in reordered.nodes)
        restored.record("structure", asdict(restored_b.snapshot()))
        assert restored.invoke("APPLY_DRAFT", target=b_target, state=restored.field_state(restored_b),
                               applied=False).value("REASON") == ("unknown_target",)
        restored.invoke("CANCEL_DRAFT", target=restored_b)
        for title in (new["shared"][0], new["detail"][0]):
            x11.close(x11.find(title)[1])
            eventually(lambda: not x11.find(title), f"restored {title} closed")
        restored.close()
    finally:
        x11.cleanup()


def status_regression(args):
    import cjgui_generated_client as operation
    from cjgui_ui_document import read_ui_document

    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    app = args.app
    occupied = app / "occupiedlinux.cjgui"
    output = app / "summarylinux.cjgui"
    assert not occupied.exists() and not output.exists()
    try:
        x11.start()
        host = MixedWorkspace(x11, app, "mixed", args.evidence / "Main interface.cjgui", operation)
        host.click(1901)
        host.click(1903)
        host.line(r"CJGUI_LINUX_SCENE node=424 kind=1 ")
        host.accepted(host.summary, make_document(operation, summary=True), "summary-structure")
        default_window = x11.find(host.title)
        default_size = tuple(map(int, default_window.group(4, 5)))
        x11.native("x11-mixed-peer", "resize", host.window, 600, 480)
        eventually(lambda: x11.find(host.title).group(4, 5) == ("600", "480"), "600x480 real resize")
        host.wheel("down", 1)
        occupied.write_bytes(b"existing bytes")
        path, save = host.path_row()
        host.replace(path, occupied.name)
        host.click(save)
        host.line(r"^PRESET_UI_DOCUMENT .*applied=false reason=ui_document_save_as_target_exists ")
        assert occupied.read_bytes() == b"existing bytes"
        host.replace(path, output.name)
        host.click(save)
        host.line(r"^PRESET_UI_DOCUMENT .*applied=true reason=saved_as ")
        assert read_ui_document(output).structure_document().nodes[1].key == "summary-check"

        def record_frame(name):
            path, button = host.path_row()
            nodes = {int(match[1]): match for match in SCENE.finditer(host.latest_scene())}
            path_node = nodes[path]
            x, y, width, height = map(int, path_node.group(3, 4, 5, 6))
            status = max((node for node in nodes.values() if node[2] == "3" and
                          x <= int(node[3]) <= x + 24 and int(node[5]) > width and
                          int(node[4]) + int(node[6]) <= y), key=lambda node: int(node[4]))
            assert int(status[6]) >= 5 * 14, status[0]
            host.record(name + "-geometry", {"status": status[0], "path": path_node[0], "save_as": nodes[button][0]})
            host.screenshot(name)

        # Afford the scroll/paint owner its accepted geometry before reading it.
        eventually(lambda: output.exists() and host.node(path), "saved narrow path still hit-testable")
        record_frame("saved-narrow")
        x11.native("x11-mixed-peer", "resize", host.window, *default_size)
        eventually(lambda: tuple(map(int, x11.find(host.title).group(4, 5))) == default_size, "restored default size")
        host.wheel("up", 12)
        record_frame("saved-restored-size")
        # A long absolute path makes the status and result wrap independently.
        parent = app / ("a" * 56) / ("b" * 56)
        parent.mkdir(parents=True)
        long_path = parent / "summary-long.cjgui"
        path, save = host.path_row()
        host.replace(path, str(long_path))
        host.click(save)
        eventually(long_path.is_file, "long path save")
        host.wheel("down", 1)
        record_frame("saved-long-default")
        x11.native("x11-mixed-peer", "resize", host.window, 600, 480)
        eventually(lambda: x11.find(host.title).group(4, 5) == ("600", "480"), "long path narrow resize")
        host.wheel("down", 3)
        record_frame("saved-long-narrow")
        x11.native("x11-mixed-peer", "resize", host.window, *default_size)
        eventually(lambda: tuple(map(int, x11.find(host.title).group(4, 5))) == default_size, "restore long path size")
        host.wheel("up", 12)
        record_frame("saved-long-restored-size")
        assert occupied.read_bytes() == b"existing bytes"
        host.close()
    finally:
        x11.cleanup()


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    for path in ("app", "toolchain", "tools", "evidence"):
        parser.add_argument(path, type=lambda value: Path(value).resolve())
    parser.add_argument("--display", type=int, default=96)
    parser.add_argument("--status", action="store_true", help="verify the same SDK's mixed-workspace status")
    args = parser.parse_args()
    if args.status:
        import tomllib
        dependency = tomllib.loads((args.app / "cjpm.toml").read_text())["dependencies"]["cjgui"]["path"]
        sys.path.insert(0, str((args.app / dependency / "shared_operation_core").resolve()))
    else:
        sys.path.insert(0, str(args.app / "model-tools"))
    args.evidence.mkdir(mode=0o700)
    (status_regression if args.status else run)(args)
