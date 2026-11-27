#!/usr/bin/env python3
"""Exercise the ordinary Linux prototype with a private IBus/libpinyin service."""
from argparse import ArgumentParser
from dataclasses import asdict, replace
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

from mixed_workspace_run import MixedWorkspace, X11, eventually, make_document
from prototype_workspace_run import Workspace
from singleline_viewport_run import LONG, latest_visual, utf16


PREEDIT = r"^\[cjgui-linux-ime\] preedit draw .*text={}\s*$"
SPOT = re.compile(r"^CJGUI_IME_SPOT x=([\d.]+) y=([\d.]+) h=([\d.]+) focused=1$", re.M)
GEOMETRY = re.compile(r"^WINDOW id=(\S+) x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+) override=1 class=.+$", re.M)


def line(host, pattern, start=0):
    return eventually(lambda: re.search(pattern, host.log.read_text()[start:], re.M), pattern, seconds=12)


class Ibus:
    def __init__(self, x11):
        self.x11 = x11
        self.process = None
        for name, value in (("preload-engines", "['libpinyin']"), ("use-global-engine", "true")):
            self.command("gsettings", "set", "org.freedesktop.ibus.general", name, value)

    def command(self, *args, check=True):
        return subprocess.run(args, env=self.x11.env, capture_output=True, check=check, text=True, timeout=10)

    def owner(self):
        result = self.x11.native("x11-ime-peer", "owner", "@server=ibus")
        return int(result.stdout.decode().split()[1], 16)

    def start(self, label, *, panel="/usr/libexec/ibus-ui-gtk3"):
        assert self.process is None and self.owner() == 0
        self.process, _ = self.x11.spawn(["ibus-daemon", "--xim", f"--panel={panel}",
            "--emoji-extension=disable"], label, env=self.x11.env)
        def ready():
            if self.process.poll() is not None or not self.owner():
                return None
            engines = self.command("ibus", "list-engine", check=False)
            return engines.stdout if engines.returncode == 0 and "libpinyin" in engines.stdout else None
        engine_list = eventually(ready, "IBus XIM selection and reachable engine registry", seconds=18)
        (self.x11.directory / (label + "-engines.txt")).write_text(engine_list)
        return {"pid": self.process.pid, "selection_owner": hex(self.owner())}

    def activate(self):
        def selected():
            result = self.command("ibus", "engine", check=False)
            if result.stdout.strip() == "libpinyin":
                return True
            self.command("ibus", "engine", "libpinyin", check=False)
            return False
        eventually(selected, "real libpinyin engine active", seconds=10)

    def stop(self):
        assert self.process is not None and self.process.poll() is None
        self.command("ibus", "exit")
        assert self.process.wait(timeout=10) == 0
        eventually(lambda: self.owner() == 0, "old XIM selection owner retired")
        self.process = None


def focus(host, entry):
    native = host.x11.find(entry[0])[1]
    host.x11.native("x11-motion-peer", "map", native)
    host.focus(entry[0])
    node = host.click_instance(entry, field="body")
    eventually(lambda: host.interaction(entry[2]).value("WINDOW_FOCUS") == (node.semantic_id,), "body focused")
    return node


def state(host, entry, expected=None):
    target = entry[3]
    if expected is not None:
        eventually(lambda: host.field(target, "body").draft == expected, f"exact owner draft {expected[-32:]!r}")
    return asdict(host.field_state(target))


def compose(host, keys, text):
    marker = len(host.log.read_text())
    stamp = time.monotonic_ns()
    host.type(keys)
    line(host, PREEDIT.format(re.escape(text)), marker)
    return marker, stamp


def candidate(host, entry, name, *, root_image=True):
    observation = {}
    def position():
        spots = list(SPOT.finditer(host.log.read_text()))
        if not spots:
            return None
        spot_x, spot_y, height = map(float, spots[-1].groups())
        app = host.x11.find(entry[0])
        root_x, root_y = map(int, app.group(2, 3))
        expected = (root_x + int(spot_x), root_y + int(spot_y + height))
        actual = host.x11.native("x11-ime-peer", "windows", "ibus").stdout.decode()
        observation.update(application=app.groups(), expected=expected, spot=spots[-1][0], raw=actual)
        for item in GEOMETRY.finditer(actual):
            x, y, width, height = map(int, item.groups()[1:])
            if width > 100 and height >= 30 and abs(x - expected[0]) <= 8 and abs(y - expected[1]) <= 8:
                return {**observation, "candidate": item.groups()}
        return None
    try:
        record = eventually(position, "mapped IBus panel coincides with the current caret", seconds=5)
    except AssertionError:
        host.record(name + "-miss", observation)
        if root_image:
            host.x11.native("xutil", "shot", "0", host.x11.directory / f"{name}-miss-root.ppm")
        raise
    host.record(name, record)
    if root_image:
        host.x11.native("xutil", "shot", "0", host.x11.directory / f"{name}-root.ppm")
    else:
        host.x11.native("xutil", "shot", record["candidate"][0], host.x11.directory / f"{name}-panel.ppm")
    return record


def cancel(host, marker):
    host.key("Escape")
    line(host, r"^(?:\[cjgui-linux-ime\] preedit done |CJGUI_COMPOSITION_CANCEL_PHASE id=)", marker)
    def no_panel():
        raw = host.x11.native("x11-ime-peer", "windows", "ibus").stdout.decode()
        return not any(int(item[4]) > 100 and int(item[5]) >= 30 for item in GEOMETRY.finditer(raw))
    eventually(no_panel, "system candidate unmapped after Escape")


def prepare_case(host, catalog, service, *, panel="/usr/libexec/ibus-ui-gtk3"):
    primary, sibling = catalog["detail"], catalog["shared"]
    host.arrange(primary[0], 68, 95, 740, 580)
    host.arrange(sibling[0], 896, 90, 372, 580)
    focus(host, primary)
    host.invoke("EDIT_DRAFT_TEXT", target=sibling[3], field="body", text=LONG)
    state(host, primary, LONG)
    host.key("End")
    host.type("X")
    initial = LONG + "X"
    state(host, primary, initial)
    marker = len(host.log.read_text())
    start = service.start("first-ibus", panel=panel)
    primary_xid = host.x11.find(primary[0])[1]
    sibling_xid = host.x11.find(sibling[0])[1]
    line(host, rf"^\[cjgui-linux-ime\] IC created .*ime_focused=1 window={primary_xid}$", marker)
    line(host, rf"^\[cjgui-linux-ime\] IC created .*window={sibling_xid}$", marker)
    service.activate()
    host.record("late-arrival", {"first_service": start, "pid": host.pid, "native_windows": [primary_xid, sibling_xid]})
    return initial


def delayed_panel_case(host, catalog, initial, service):
    x11 = host.x11
    panel, _ = x11.spawn(["/usr/libexec/ibus-ui-gtk3"], "delayed-panel", env=x11.env)
    address = service.command("ibus", "address").stdout.strip()
    assert address
    def panel_connected():
        assert panel.poll() is None
        reply = service.command("gdbus", "call", "--address", address,
                                "--dest", "org.freedesktop.DBus", "--object-path", "/org/freedesktop/DBus",
                                "--method", "org.freedesktop.DBus.NameHasOwner", "org.freedesktop.IBus.Panel",
                                check=False)
        return reply.returncode == 0 and reply.stdout.strip() == "(true,)"
    eventually(panel_connected, "late IBus GTK3 panel registered with the input service")
    primary = catalog["detail"]
    marker, _ = compose(host, "nihao", "你好")
    candidate(host, primary, "first-mark-after-late-panel")
    state(host, primary, initial)
    cancel(host, marker)
    state(host, primary, initial)


def spot_case(host, catalog, initial):
    primary = catalog["detail"]
    body = host.instance(primary[3], field="body")
    marker, _ = compose(host, "nihao", "你好")
    state(host, primary, initial)
    wide = latest_visual(host, body.node_id, utf16(initial), marker)
    assert wide["offset"] > 0
    assert wide["bytes"] == len((initial + "你好").encode())
    candidate(host, primary, "candidate-at-long-end")
    move = len(host.log.read_text())
    host.arrange(primary[0], 118, 145, 740, 580)
    line(host, SPOT.pattern, move)
    host.record("panel-before-content-refresh",
                host.x11.native("x11-ime-peer", "windows", "ibus").stdout.decode())
    # The system GTK3 panel applies its new cursor location on the next
    # candidate content update. Down advances selection without committing.
    host.key("Down")
    candidate(host, primary, "candidate-after-window-move")
    size = len(host.log.read_text())
    host.arrange(primary[0], 118, 145, 620, 550)
    # Native resize can publish an intermediate clip before the new scene.
    # Wait for the accepted field viewport before asking IBus for new content.
    right = re.escape(f"{wide['right'] - 120:.2f}")
    line(host, rf"^CJGUI_LINUX_SINGLELINE node={body.node_id} .* viewport=[\d.]+:{right} ", size)
    host.key("Down")
    candidate(host, primary, "candidate-after-narrow")
    cancel(host, marker)
    state(host, primary, initial)
    _, stamp = compose(host, "nihao", "你好")
    confirm = time.monotonic_ns()
    host.key("space")
    accepted = state(host, primary, initial + "你好")
    host.record("commit-latency", {"composition_input_ns": stamp, "confirm_input_ns": confirm,
                                   "owner_read_ns": time.monotonic_ns(), "owner": accepted})
    value = initial + "你好"
    before = len(host.log.read_text())
    host.key("Home")
    head = latest_visual(host, body.node_id, 0, before, anchor=0)
    assert head["offset"] == 0
    host.key("Shift+Right")
    host.key("Shift+Right")
    compose(host, "zai", "在")
    host.key("space")
    value = "在" + value[2:]
    state(host, primary, value)
    host.key("End")
    host.key("Shift+Left")
    host.key("Shift+Left")
    reverse = latest_visual(host, body.node_id, utf16(value) - 2, anchor=utf16(value))
    compose(host, "zai", "在")
    host.key("space")
    value = value[:-2] + "在"
    state(host, primary, value)
    host.arrange(primary[0], 118, 145, 740, 580)
    host.key("Left")
    before = latest_visual(host, body.node_id, utf16(value) - 1)
    x, y = map(int, host.x11.find(primary[0]).group(2, 3))
    origin = len(host.log.read_text())
    host.x11.native("xutil", "click", round(x + before["x"]), round(y + before["y"] + before["h"] / 2))
    click = latest_visual(host, body.node_id, utf16(value) - 1, origin, anchor=utf16(value) - 1)
    compose(host, "nihao", "你好")
    host.key("space")
    final = value[:-1] + "你好" + value[-1]
    host.record("selected-and-clicked",
                {"head": head, "reverse": reverse, "click": click, "owner": state(host, primary, final)})
    host.screenshot(primary[0], "long-end-after-pointer-insert")


def structure_during_preedit(host, primary, separate):
    from cjgui_generated_client import GeneratedProperty, GeneratedStructureDocument
    from cjgui_generated_edit import structure_from_snapshot

    target = primary[3]
    before = target.snapshot()
    structure = structure_from_snapshot(before)
    field = next(node for node in structure.nodes if node.field_id == "body")
    assert not field.property("textColor")
    styled = replace(field, properties=(*field.properties, GeneratedProperty("textColor", "#455E72FF")))
    document = GeneratedStructureDocument(structure.format_version, structure.compositions,
                                          tuple(styled if node == field else node for node in structure.nodes))
    submit = target.submit_document(document, before.accepted_structure_version)
    receipt = target.wait_for_candidate(submit.ticket(), timeout_ms=10000)
    assert receipt.terminal_state == "ACCEPTED", receipt
    accepted = target.snapshot()
    assert accepted.accepted_structure_version > before.accepted_structure_version
    current = host.catalog()["detail"]
    assert current[3].target == target.target and current[4] == primary[4]
    assert "#455E72FF" in accepted.structure_text

    unrelated = separate[3]
    old_other = unrelated.snapshot()
    other = structure_from_snapshot(old_other)
    first, second, third, *rest = other.nodes
    reordered = GeneratedStructureDocument(other.format_version, other.compositions,
                                           (first, third, second, *rest))
    submitted = unrelated.submit_document(reordered, old_other.accepted_structure_version)
    reflow = unrelated.wait_for_candidate(submitted.ticket(), timeout_ms=10000)
    assert reflow.terminal_state == "ACCEPTED", reflow

    rejected_nodes = tuple(replace(node, field_id="notPublished") if node.field_id == "body" else node
                           for node in document.nodes)
    illegal = replace(document, nodes=rejected_nodes)
    rejected = target.submit_document(illegal, accepted.accepted_structure_version)
    assert not rejected.candidate_accepted and rejected.reason == "unknown_field", rejected
    assert target.snapshot().accepted_structure_version == accepted.accepted_structure_version
    host.record("structure-during-composition",
                {"style": asdict(receipt), "unrelated_reorder": asdict(reflow), "rejected": asdict(rejected)})


def owner_case(host, catalog, initial):
    primary, review, separate = (catalog[key] for key in ("detail", "shared", "separate"))
    original_mark, _ = compose(host, "nihao", "你好")
    assert state(host, primary, initial)["draft_version"] == state(host, review, initial)["draft_version"]
    original = state(host, primary)
    host.invoke("EDIT_DRAFT_TEXT", target=separate[3], field="body", text="无关区域")
    host.arrange(review[0], 904, 120, 364, 545)
    after = state(host, primary, initial)
    for key in ("owner_resource_id", "draft_version", "applied_version"):
        assert after[key] == original[key], (key, original[key], after[key])
    retained = ("field_id", "resource_id", "draft", "applied", "focused", "selection_start",
                "selection_end", "field_version")
    def fields(snapshot):
        return [tuple(field[key] for key in retained) for field in snapshot["fields"]]
    assert fields(after) == fields(original)
    host.record("unrelated-owner", {"before": original, "after": after})
    structure_during_preedit(host, primary, separate)
    compose(host, "zai", "你好在")
    state(host, primary, initial)
    host.screenshot(primary[0], "retained-composition-after-structure")
    cancel(host, original_mark)
    compose(host, "nihao", "你好")
    before_write = len(host.log.read_text())
    host.invoke("EDIT_DRAFT_TEXT", target=review[3], field="body", text="外部写入 𠀋")
    state(host, primary, "外部写入 𠀋")
    line(host, r"^\[cjgui-linux-ime\] retire composition context ", before_write)
    compose(host, "zai", "在")
    host.key("space")
    host.record("external-continue", state(host, primary, "外部写入 𠀋在"))
    state(host, review, "外部写入 𠀋在")
    host.invoke("APPLY_DRAFT", target=review[3])
    assert host.field(primary[3], "body").applied == "外部写入 𠀋在"
    host.key("End")
    compose(host, "nihao", "你好")
    host.click_matching(primary, lambda semantic: semantic.endswith("list-row-navigation-1"))
    rebound = eventually(lambda: (rows := host.catalog())["detail"][3].target != primary[3].target and rows,
                         "detail now points to record B")
    new_field = rebound["detail"]
    focus(host, new_field)
    host.key("End")
    host.key("space")
    ending = host.field(new_field[3], "body").draft
    assert ending in ("无关区域", "无关区域 "), ending
    compose(host, "zai", "在")
    host.key("space")
    host.record("owner-rebind", state(host, new_field, ending + "在"))
    state(host, review, "外部写入 𠀋在")
    host.invoke("WS_SAVE_UI")


def recovery_case(host, catalog, service):
    primary, review = catalog["detail"], catalog["shared"]
    node = focus(host, primary)
    host.key("End")
    initial = host.field(primary[3], "body").draft
    samples = {"attached-before-idle": host.sample()}
    time.sleep(5)
    samples["attached-after-idle"] = host.sample()
    compose(host, "nihao", "你好")
    raw_xid = host.x11.find(primary[0])[1]
    before = len(host.log.read_text())
    service.stop()
    line(host, rf"^\[cjgui-linux-ime\] IM destroyed window={raw_xid}$", before)
    eventually(lambda: (found := host.x11.find(primary[0])) and found[1] == raw_xid,
               "same mapped application window after IBus teardown")
    state(host, primary, initial)
    assert host.interaction(primary[2]).value("WINDOW_FOCUS") == (node.semantic_id,)
    host.type("Q")
    state(host, primary, initial + "Q")
    samples["service-off-two-windows"] = host.sample()
    old_identity = review[2]
    host.x11.native("x11-mixed-peer", "destroy", host.x11.find(review[0])[1])
    eventually(lambda: len(host.catalog()) == 2, "old sibling targets removed")
    assert host.client.get_window_progress(old_identity).value("ERROR") == ("unknown_window_target",)
    mark = len(host.log.read_text())
    restarted = service.start("second-ibus")
    line(host, rf"^\[cjgui-linux-ime\] IC created .*ime_focused=1 window={raw_xid}$", mark)
    assert host.interaction(primary[2]).value("WINDOW_FOCUS") == (node.semantic_id,)
    service.activate()
    compose(host, "zai", "在")
    host.key("space")
    state(host, primary, initial + "Q在")
    reopen = next(item.name for item in host.session.action_signatures()
                  if item.name.startswith("WORKSPACE_REOPEN_") and item.name.endswith(review[1].upper()))
    host.invoke(reopen)
    newest = eventually(lambda: rows if len(rows := host.catalog()) == 4 else None,
                       "reopened sibling targets", seconds=12)
    new = newest["shared"]
    assert new[2] != old_identity and new[3].target != review[3].target
    focus(host, new)
    host.key("End")
    compose(host, "nihao", "你好")
    host.key("space")
    result = state(host, new, initial + "Q在你好")
    state(host, primary, initial + "Q在你好")
    samples["restored-before-idle"] = host.sample()
    time.sleep(5)
    samples["restored-after-idle"] = host.sample()
    for prefix in ("attached", "restored"):
        start, end = samples[prefix + "-before-idle"], samples[prefix + "-after-idle"]
        assert end["fd"] == start["fd"], samples
        assert (end["cpu_s"] - start["cpu_s"]) / (end["monotonic_s"] - start["monotonic_s"]) < 0.20, samples
    assert samples["restored-after-idle"]["fd"] <= samples["attached-after-idle"]["fd"], samples
    host.record("resource-samples", samples)
    compose(host, "nihao", "你好")
    x11_window = host.x11.find(new[0])[1]
    host.x11.native("x11-mixed-peer", "destroy", x11_window)
    eventually(lambda: len(host.catalog()) == 2, "reopened window retired during live preedit")
    assert host.client.get_window_progress(new[2]).value("ERROR") == ("unknown_window_target",)
    assert service.owner() == int(restarted["selection_owner"], 16)
    focus(host, primary)
    host.key("End")
    compose(host, "zai", "在")
    host.key("space")
    survivor = state(host, primary, initial + "Q在你好在")
    host.record("restored", {"new_service": restarted, "pid": host.pid,
                             "old_target": old_identity, "new_target": new[2],
                             "reopened_xid": x11_window, "reopened_owner": result,
                             "surviving_owner": survivor})


def close(host):
    targets = host.catalog()
    for key in ("detail", "shared", "separate"):
        if key not in targets:
            continue
        row = targets[key]
        if any(action.name == "CANCEL_DRAFT" and action.available for action in host.field_state(row[3]).actions):
            host.invoke("CANCEL_DRAFT", target=row[3])
    host.invoke("WS_SAVE_SESSION")
    windows = {row[0]: row[2] for row in reversed(list(targets.values()))}
    for title, identity in windows.items():
        window = host.x11.find(title)
        if window:
            host.x11.close(window[1])
            try:
                eventually(lambda: not host.x11.find(title), f"{title} retired", seconds=3)
            except AssertionError:
                result = host.client.get_window_context(identity)
                assert any(node[0] == "workspace-window-cancel-close" for node in result.values("WINDOW_NODE")), result.raw
                host.record("close-guard-" + window[1], result.raw)
                host.x11.close(window[1])
                eventually(lambda: not host.x11.find(title), f"{title} retired")
    host.close()


def mixed_case(args, x11, service):
    import cjgui_generated_client as operation

    host = MixedWorkspace(x11, args.app, "print", args.evidence / "Print interface.cjgui", operation)
    host.accepted(host.main, make_document(operation), "generated-cards")
    field = eventually(lambda: host.session.target_instances(host.main.target).instance("cardA", "name"),
                       "generated print name field")
    host.click(field.node_id)
    eventually(lambda: host.interaction().value("WINDOW_FOCUS") == (field.semantic_id,),
               "print preset owns the clicked field focus")
    host.key("End")
    before = host.form("cardA", "before")
    untouched = host.form("cardB", "independent-before")
    initial = host.job("cardA").draft
    service.start("first-ibus")
    line(host, rf"^\[cjgui-linux-ime\] IC created .*ime_focused=1 window={host.window}$")
    service.activate()
    marker, _ = compose(host, "nihao", "你好")
    assert host.job("cardA").draft == initial
    candidate(host, (host.title,), "print-preedit")
    host.applied("cardA", "EDIT_DRAFT_TEXT", "外部打印 𠀋")
    eventually(lambda: host.job("cardA").draft == "外部打印 𠀋", "accepted external print body")
    line(host, r"^\[cjgui-linux-ime\] retire composition context ", marker)
    compose(host, "zai", "在")
    host.key("space")
    eventually(lambda: host.job("cardA").draft == "外部打印 𠀋在", "new print composition committed")
    host.applied("cardA", "APPLY_DRAFT")
    assert host.job("cardA").applied == "外部打印 𠀋在"
    after = host.form("cardA", "after-apply")
    assert after.applied_version > before.applied_version
    marker, _ = compose(host, "nihao", "你好")
    cancel(host, marker)
    assert host.job("cardA").draft == host.job("cardA").applied == "外部打印 𠀋在"
    host.form("cardA", "after-escape")
    independent = host.form("cardB", "independent-after")
    assert independent.draft_version == untouched.draft_version
    offset = len(host.log.read_text())
    x11.close(host.window)
    def responded():
        if host.process.poll() is not None:
            return "closed"
        if "PRESET_UI_CLOSE blocked " in host.log.read_text()[offset:]:
            return "blocked"
        return None
    response = eventually(responded, "normal print workspace close decision")
    if response == "blocked":
        host.click(434)  # The ordinary Save All control in the close panel.
        host.line(r"^PRESET_UI_CLOSE save_all=done closing$")
    host.close(send=False)


def desktop_case(host, entries, service):
    primary = entries["detail"]
    node = focus(host, primary)
    host.key("End")
    initial = host.field(primary[3], "body").draft
    started = service.start("first-ibus")
    xid = host.x11.find(primary[0])[1]
    line(host, rf"^\[cjgui-linux-ime\] IC created .*ime_focused=1 window={xid}$")
    service.activate()
    marker, _ = compose(host, "nihao", "你好")
    candidate(host, primary, "desktop-candidate", root_image=False)
    host.screenshot(primary[0], "desktop-preedit")
    assert host.interaction(primary[2]).value("WINDOW_FOCUS") == (node.semantic_id,)
    state(host, primary, initial)
    cancel(host, marker)
    state(host, primary, initial)
    compose(host, "nihao", "你好")
    host.key("space")
    host.record("desktop-commit", {"service": started, "xid": xid,
                                   "pid": host.pid, "owner": state(host, primary, initial + "你好")})
    host.screenshot(primary[0], "desktop-committed")


def run(args):
    args.evidence.mkdir(mode=0o700)
    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    private = ("DBUS_SESSION_BUS_ADDRESS", "HOME", "XDG_RUNTIME_DIR", "GIO_USE_VFS", "NO_AT_BRIDGE",
               "GSETTINGS_BACKEND", "LANG")
    environment = {key: os.environ[key] for key in private}
    environment.update(XMODIFIERS="@im=ibus", GDK_BACKEND="x11")
    if args.real_xauthority is not None:
        environment["XAUTHORITY"] = str(args.real_xauthority)
    x11.env.update(environment)
    x11.sdk_env.update(environment, CJGUI_IME_DEBUG="1", CJGUI_LINUX_CARET_TRACE="1")
    os.environ["XAUTHORITY"] = x11.env["XAUTHORITY"]
    service = None
    try:
        if args.case != "desktop":
            x11.start()
        else:
            assert args.real_xauthority is not None
            assert b"FIND none" in x11.native("xutil", "find", "unused title", check=False).stdout
        service = Ibus(x11)
        if args.case == "mixed":
            mixed_case(args, x11, service)
            service.stop()
            return
        project = args.evidence / "IME project"
        shutil.copytree(args.app / "prototype-templates/workspace", project)
        if args.case == "desktop":
            descriptor = project / "prototype.json"
            configuration = json.loads(descriptor.read_text())
            for window in configuration["windows"]:
                window["title"] += " · Linux IME " + str(os.getpid())
            descriptor.write_text(json.dumps(configuration, ensure_ascii=False))
        host = Workspace(x11, args.app, project, "ime")
        targets = host.catalog()
        if args.case == "desktop":
            initial = None
        elif args.case == "delayed-panel":
            initial = prepare_case(host, targets, service, panel="disable")
        else:
            initial = prepare_case(host, targets, service)
        if args.case == "desktop":
            desktop_case(host, targets, service)
        elif args.case == "delayed-panel":
            delayed_panel_case(host, targets, initial, service)
        elif args.case == "spot":
            spot_case(host, targets, initial)
        elif args.case == "owner":
            owner_case(host, targets, initial)
        else:
            recovery_case(host, targets, service)
        close(host)
        service.stop()
    finally:
        if service is not None and service.process is not None and service.process.poll() is None:
            service.command("ibus", "exit", check=False)
        x11.cleanup()


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    for name in ("app", "tools", "toolchain", "evidence"):
        parser.add_argument(name, type=lambda value: Path(value).resolve())
    parser.add_argument("--display", type=int, default=96)
    parser.add_argument("--case", choices=("spot", "owner", "recovery", "mixed", "desktop", "delayed-panel"),
                        required=True)
    parser.add_argument("--real-xauthority", type=Path)
    options = parser.parse_args()
    if (options.case == "desktop") != (options.real_xauthority is not None):
        parser.error("--real-xauthority is required only for the desktop case")
    if options.case == "mixed":
        import tomllib
        config = tomllib.loads((options.app / "cjpm.toml").read_text())
        framework = (options.app / config["dependencies"]["cjgui"]["path"]).resolve()
        sys.path.insert(0, str(framework / "shared_operation_core"))
    else:
        sys.path.insert(0, str(options.app / "model-tools"))
    run(options)
