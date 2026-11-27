#!/usr/bin/env python3
"""Verify the extracted SDK and the detached preview in one private Xvfb session."""
from argparse import ArgumentParser
from dataclasses import asdict, replace
import importlib.util
import json
import os
from pathlib import Path
import re
import secrets
import signal
import subprocess
import sys
import time


WINDOW = re.compile(r"win=(\S+) x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)")
SCENE = re.compile(
    r"^CJGUI_LINUX_SCENE node=(\d+) kind=(\d+) x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+) "
    r"tx=(-?\d+\.\d) ty=(-?\d+\.\d) clip=(-?\d+),(-?\d+),(\d+),(\d+) interactive=(\d+)$",
    re.MULTILINE,
)
def eventually(probe, description, seconds=7):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        got = probe()
        if got:
            return got
        time.sleep(0.060)
    raise AssertionError(description)


class X11:
    def __init__(self, tools, directory, display, toolchain):
        self.tools = tools
        self.directory = directory
        self.processes = []
        self.descriptors = []
        auth = directory / "xauth"
        auth.touch(mode=0o600)
        for folder in ("home", "runtime"):
            (directory / folder).mkdir(mode=0o700)
        self.env = dict(HOME=str(directory / "home"), PATH="/usr/bin:/bin", LANG="C.utf8",
                        DISPLAY=display, XAUTHORITY=str(auth), XDG_RUNTIME_DIR=str(directory / "runtime"),
                        VK_ICD_FILENAMES="/usr/share/vulkan/icd.d/lvp_icd.aarch64.json",
                        PYTHONDONTWRITEBYTECODE="1")
        self.sdk_env = dict(self.env, CJGUI_CANGJIE_TOOLCHAIN=str(toolchain),
                            CJGUI_LINUX_SCENE_TRACE="1", CJGUI_LINUX_GPU_TRACE="1")

    def start(self):
        auth = self.env["XAUTHORITY"]
        display = self.env["DISPLAY"]
        assert not Path("/tmp/.X11-unix/X" + display[1:]).exists(), display
        subprocess.run(["xauth", "-f", auth, "add", display, ".", secrets.token_hex(16)],
                       env=self.env, check=True)
        self.spawn(["Xvfb", display, "-screen", "0", "1280x960x24", "-auth", auth, "-nolisten", "tcp"],
                   "xserver", env=self.env)
        eventually(lambda: b"FIND none" in self.native("xutil", "find", "unused title", check=False).stdout,
                   "private authenticated X server")

    def spawn(self, command, label, *, env, cwd=None):
        log = self.directory / f"{label}.log"
        with log.open("wb") as stream:
            child = subprocess.Popen(command, cwd=cwd, env=env, stdout=stream, stderr=subprocess.STDOUT)
        self.processes.append(child)
        return child, log

    def native(self, tool, *arguments, check=True):
        return subprocess.run([self.tools / tool, *map(str, arguments)], env=self.env,
                              capture_output=True, check=check, timeout=6)

    def find(self, title):
        result = self.native("xutil", "find", title, check=False)
        return WINDOW.search(result.stdout.decode())

    def close(self, window):
        self.native("xdnd_peer", window, "close")

    def cleanup(self):
        for child in reversed(self.processes):
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
        # A crashed runtime can leave its own private connection directory.
        for descriptor in self.descriptors:
            if descriptor.parent.is_dir() and descriptor.parent.stat().st_uid == os.getuid():
                for peer in (descriptor, descriptor.parent / "shared-operation.sock"):
                    peer.unlink(missing_ok=True)
                descriptor.parent.rmdir()
        (self.directory / "xauth").unlink(missing_ok=True)


class MixedWorkspace:
    title = "打印预设"

    def __init__(self, x11, app, label, document, operation):
        self.x11 = x11
        self.app = app
        self.label = label
        self.process, self.log = x11.spawn([app / "run.sh", "run", "--", "--collaboration",
                                          "--ui-document", document], label, env=x11.sdk_env, cwd=app)
        pattern = r"^CJGUI_MIXED_FORM_READY DESCRIPTOR_PATH (/tmp/tmpDir\w+/connection\.cjgui)$"
        self.descriptor = Path(eventually(lambda: self.pattern(pattern), "descriptor after ordinary launch")[1])
        x11.descriptors.append(self.descriptor)
        self.session = operation.GeneratedUiSession.connect(str(self.descriptor))
        self.client = self.session.client
        window = eventually(lambda: x11.find(self.title), "ordinary print preset window")
        self.window = window[1]
        self.target = self.client.get_window_targets().value("WINDOW_TARGET")[0]
        targets = {fields[4].removeprefix("region="): fields[1]
                   for line in self.session.ui_targets().splitlines() if line.startswith("TARGET ")
                   for fields in [line.split()]}
        assert set(targets) == {"main", "summary"} and len(set(targets.values())) == 2
        self.main = operation.GeneratedUiTargetSession(self.session, targets["main"])
        self.summary = operation.GeneratedUiTargetSession(self.session, targets["summary"])
        self.operation = operation
        x11.native("xutil", "focus", self.window)
        self.elf_pid = json.loads(self.line(r"CJGUI_LINUX_RUN (.*)")[1])["pid"]
        self.record("targets", targets)
        self.record("x11-window", window[0])
        self.record("progress-start", self.client.get_window_progress(self.target).raw)

    def record(self, name, data):
        (self.x11.directory / f"{self.label}-{name}.json").write_text(
            json.dumps(data, default=str, ensure_ascii=False, indent=2) + "\n")

    def pattern(self, pattern):
        return re.search(pattern, self.log.read_text(errors="replace"), re.MULTILINE)

    def line(self, pattern):
        return eventually(lambda: self.pattern(pattern), pattern)

    def node(self, node_id, *, interactive=True):
        for match in reversed(list(SCENE.finditer(self.log.read_text(errors="replace")))):
            if int(match[1]) != node_id:
                continue
            if interactive and int(match[13]) != 1:
                return None
            x, y, w, h = map(int, match.group(3, 4, 5, 6))
            tx, ty = map(float, match.group(7, 8))
            cx, cy, cw, ch = map(int, match.group(9, 10, 11, 12))
            # The coordinates logged by native are layout plus translation.
            # Clip against the actual mapped X11 window and native scissor.
            win = self.x11.find(self.title)
            if not win:
                return None
            root_x, root_y, width, height = map(int, win.groups()[1:])
            left, top = max(0, int(x + tx), cx), max(0, int(y + ty), cy)
            right = min(width, int(x + tx + w), cx + cw)
            bottom = min(height, int(y + ty + h), cy + ch)
            if left < right and top < bottom:
                return root_x + (left + right) // 2, root_y + (top + bottom) // 2
            return None
        return None

    def path_row(self):
        latest = {int(match[1]): match for match in SCENE.finditer(self.latest_scene())}
        paths = [match for match in latest.values() if int(match[2]) == 5 and
                 int(match[5]) > 300 and self.node(int(match[1]))]
        assert len(paths) == 1, [(match[1], match.group(3, 4, 5, 6)) for match in paths]
        path = paths[0]
        controls = [match for match in latest.values() if int(match[2]) == 4 and
                    match[4] == path[4] and int(match[3]) > int(path[3]) and self.node(int(match[1]))]
        assert len(controls) == 2, controls
        save_as = max(controls, key=lambda item: int(item[3]))
        return int(path[1]), int(save_as[1])

    def latest_scene(self):
        # Scoped ids from an earlier tab may still be in the log.
        return self.log.read_text(errors="replace").rsplit("CJGUI_LINUX_SCENE node=80 ", 1)[-1]

    def click(self, node_id):
        point = eventually(lambda: self.node(node_id), f"visible X11 node {node_id}")
        self.record("last-click", {"node": node_id, "point": point})
        self.x11.native("xutil", "click", *point)

    def key(self, keysym):
        self.x11.native("xutil", "key", keysym)

    def type(self, text):
        punctuation = {".": "period", "/": "slash", "-": "minus", "_": "shift+underscore"}
        for part in re.findall(r"[a-zA-Z0-9 ]+|.", text):
            if part in punctuation:
                self.key(punctuation[part])
            else:
                assert re.fullmatch(r"[A-Za-z0-9 ]+", part), part
                self.x11.native("xutil", "type", part)

    def replace(self, node_id, text):
        self.click(node_id)
        self.key("ctrl+a")
        self.type(text)

    def screenshot(self, name):
        self.x11.native("xutil", "shot", self.window, self.x11.directory / f"{self.label}-{name}.ppm")

    def interaction(self):
        return self.client.get_window_interaction(self.target)

    def press_close_prompt(self):
        offset = self.log.stat().st_size
        self.x11.close(self.window)
        eventually(lambda: b"PRESET_UI_CLOSE blocked " in self.log.read_bytes()[offset:],
                   "window owner blocked unsaved close")

    def wheel(self, direction, count):
        win = self.x11.find(self.title)
        x, y, w, h = map(int, win.groups()[1:])
        self.x11.native("x11-mixed-peer", "wheel", x + w // 3, y + h - 85, direction, count)
        time.sleep(0.25)

    def reveal(self, node_id, direction="down"):
        for _ in range(12):
            point = self.node(node_id)
            if point:
                return point
            self.wheel(direction, 3)
        raise AssertionError(f"cannot reveal {node_id} in ordinary viewport")

    def form(self, instance, name=None):
        state = self.session.target_form_state(self.main.target, instance_key=instance)
        assert state.known and state.consistent, state
        if name:
            self.record(name, asdict(state))
        return state

    def job(self, instance):
        return next(f for f in self.form(instance).fields if f.field_id == "jobName")

    def applied(self, instance, command, value=None):
        from client import SharedOperationArgument as Argument
        state = self.form(instance)
        args = [Argument.integer("expectedDraftVersion", state.draft_version)]
        if value is not None:
            args.extend([Argument.string("fieldId", "jobName"), Argument.string("text", value)])
        reply = self.session.invoke_action(command, [state.owner_resource_id], args,
                                           expected_version=state.state_version)
        self.record(command.lower() + "-" + instance, reply.raw)
        assert reply.kind == "RESULT" and reply.boolean("APPLIED"), reply.raw

    def accepted(self, target, document, label, *, base=None, terminal="ACCEPTED"):
        current = target.snapshot().accepted_structure_version
        submit = target.submit_document(document, current if base is None else base)
        assert submit.ticket().target == target.target
        result = target.wait_for_candidate_result(submit.ticket(), timeout_ms=6000)
        self.record(label, {"submit": asdict(submit), "terminal": asdict(result)})
        assert result.outcome == "terminal" and result.last_state.terminal_state == terminal, result
        return result.last_state

    def sample(self):
        proc = Path("/proc") / str(self.elf_pid)
        stats = (proc / "stat").read_text().rsplit(")", 1)[1].split()
        fds = len(list((proc / "fd").iterdir()))
        return {"time": time.monotonic(), "ticks": int(stats[11]) + int(stats[12]),
                "rss_kib": int(stats[21]) * os.sysconf("SC_PAGE_SIZE") // 1024, "fds": fds}

    def close(self, *, send=True):
        if send:
            self.x11.close(self.window)
        assert self.process.wait(8) == 0, self.log
        assert not self.descriptor.exists() and not self.descriptor.parent.exists()
        assert not (Path("/proc") / str(self.elf_pid)).exists()
        assert self.x11.find(self.title) is None
        self.line(r"^CJGUI_MIXED_FORM_CLOSED endpoint=cleared$")
        self.record("close", {"pid": self.elf_pid, "endpoint_removed": True, "x11_window_removed": True})


def make_document(operation, *, summary=False):
    if summary:
        children = [operation.GeneratedNode(1, "summary-check", "label", None, None,
                    (operation.GeneratedProperty("text", "Linux summary"),))]
    else:
        children = [operation.GeneratedNode(1, key, "presetCard", None, None,
                    (operation.GeneratedProperty("title", f"Preset {key}"),)) for key in ("cardA", "cardB")]
    root = operation.GeneratedNode(0, "workspace", "vertical", None, None, ())
    return operation.GeneratedStructureDocument(2, (), (root, *children))


def load_consumer(app):
    spec = importlib.util.spec_from_file_location("mixed_template_client", app / "client.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run(args):
    # All paths are caller-owned extraction/build/verification directories.
    sdk, app = args.sdk, args.sdk / "Print Preset App"
    sys.path.insert(0, str(sdk / "framework/cjgui/shared_operation_core"))
    import cjgui_generated_client as operations
    from cjgui_generated_edit import structure_from_snapshot
    from cjgui_ui_document import read_ui_document
    supplied = load_consumer(app)
    assert supplied.GeneratedUiSession is operations.GeneratedUiSession
    args.evidence.mkdir(mode=0o700)
    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    try:
        x11.start()
        if not args.mixed_only:
            preview, preview_log = x11.spawn([args.preview / "run.sh"], "ui-only", env=x11.env, cwd=args.preview)
            win = eventually(lambda: x11.find("CJGUI UI Only Starter"), "detached UI-only preview")
            x11.native("xutil", "focus", win[1])
            eventually(lambda: "CJGUI_UI_ONLY_FOCUS node=6" in preview_log.read_text(), "first accepted editor focus")
            x11.native("xutil", "type", "detached")
            eventually(lambda: "a_hex=6465746163686564" in preview_log.read_text(), "detached text written")
            x11.native("xutil", "shot", win[1], args.evidence / "ui-only.ppm")
            x11.close(win[1])
            assert preview.wait(8) == 0

        docpath = args.evidence / "Print preset interface.cjgui"
        workspace = MixedWorkspace(x11, app, "mixed", docpath, operations)
        main, summary = workspace.main, workspace.summary
        capabilities = main.capabilities()
        summary_capabilities = summary.capabilities()
        assert capabilities.component("presetCard") and summary_capabilities.component("label")
        workspace.record("catalog", asdict(capabilities))
        workspace.record("summary-catalog", asdict(summary_capabilities))
        workspace.accepted(main, make_document(operations), "main-generated")
        a = workspace.form("cardA", "initial-a")
        b = workspace.form("cardB", "initial-b")
        assert a.owner_resource_id != b.owner_resource_id
        idle_start = workspace.sample()
        time.sleep(10)
        idle_end = workspace.sample()
        marker = secrets.token_hex(3)
        # Lowercase/space makes the fixture independent of modifiers on
        # systems where XKeysymToKeycode does not map punctuation aliases.
        unique = "draft " + marker
        workspace.replace(910, unique)
        eventually(lambda: workspace.job("cardA").draft == unique, "human A draft")
        new_a = workspace.form("cardA", "human-a")
        assert workspace.job("cardA").applied != unique
        assert new_a.draft_version > a.draft_version and new_a.applied_version == a.applied_version
        assert workspace.form("cardB").draft_version == b.draft_version
        workspace.applied("cardA", "EDIT_DRAFT_TEXT", "accepted " + marker)
        workspace.applied("cardA", "APPLY_DRAFT")
        assert workspace.job("cardA").applied == "accepted " + marker
        after_apply = workspace.form("cardA", "public-apply-a")
        assert after_apply.applied_version > a.applied_version
        workspace.replace(910, "cancel " + marker)
        eventually(lambda: workspace.job("cardA").draft == "cancel " + marker, "second human edit")
        workspace.click(906)
        eventually(lambda: workspace.job("cardA").draft == "accepted " + marker, "human cancel")
        after_cancel = workspace.form("cardA", "human-cancel-a")
        assert after_cancel.draft_version == after_cancel.applied_version > after_apply.applied_version
        assert [f.applied for f in after_cancel.fields] == [f.applied for f in after_apply.fields]
        assert not next(action.available for action in after_cancel.actions if action.name == "CANCEL_DRAFT")

        latent = workspace.accepted(summary, make_document(operations, summary=True),
                                    "hidden-summary-refusal", terminal="REJECTED")
        assert latent.reason == "candidate_not_prepared"
        after_refusal = workspace.form("cardA")
        assert (after_refusal.draft_version, after_refusal.applied_version) == (
            after_cancel.draft_version, after_cancel.applied_version)
        assert [(f.draft, f.applied) for f in after_refusal.fields] == [
            (f.draft, f.applied) for f in after_cancel.fields]
        workspace.record("window-before-generated", workspace.interaction().raw)
        workspace.screenshot("default")
        workspace.click(1901)
        main_page = workspace.interaction().integer("WINDOW_SCENE_VERSION")
        workspace.click(1903)
        eventually(lambda: workspace.interaction().integer("WINDOW_SCENE_VERSION") > main_page, "summary tab")
        workspace.accepted(summary, make_document(operations, summary=True), "summary-generated")
        assert summary.snapshot().accepted_structure_version == 1 and main.snapshot().accepted_structure_version == 1
        workspace.screenshot("summary")

        # Fixed actual workload: four A/B native clicks in business view with
        # four edits into the named input. Observe both private owner drafts.
        workspace.click(1901)
        running = [workspace.sample()]
        for cycle in range(4):
            card = "cardB" if cycle % 2 == 0 else "cardA"
            row = 8000000000000000011 if card == "cardB" else 8000000000000000008
            workspace.click(row)
            previous = workspace.form(card).draft_version
            value = f"{card.lower()} cycle {cycle}"
            workspace.replace(910, value)
            eventually(lambda: workspace.job(card).draft == value, f"interactive {card} {cycle}")
            assert workspace.form(card).draft_version > previous
            running.append(workspace.sample())
        assert workspace.job("cardA").draft == "carda cycle 3"
        assert workspace.job("cardB").draft == "cardb cycle 2"
        workspace.record("resource-samples", {"clock_hz": os.sysconf("SC_CLK_TCK"),
                         "idle": [idle_start, idle_end], "interactive": running})

        before_resize = workspace.interaction().integer("WINDOW_SCENE_VERSION")
        x11.native("x11-mixed-peer", "resize", workspace.window, 600, 480)
        eventually(lambda: (win := x11.find(workspace.title)) and win.group(4, 5) == ("600", "480"), "native resize")
        eventually(lambda: workspace.interaction().integer("WINDOW_SCENE_VERSION") > before_resize,
                   "accepted narrow scene")
        workspace.screenshot("narrow-business")
        workspace.wheel("down", 4)
        viewport = workspace.interaction()
        assert any(row[0] == "preset-scroll" and row[1] != "offset=0"
                   for row in viewport.values("WINDOW_VIEWPORT")), viewport.raw
        workspace.record("narrow-scrolled", viewport.raw)
        workspace.wheel("up", 12)
        workspace.click(1901)
        workspace.line(r"CJGUI_LINUX_SCENE node=424 kind=1 ")
        workspace.click(1902)
        entry = eventually(lambda: workspace.session.target_instances(main.target).instance("cardA", "name"),
                           "generated card A field in accepted scene")
        assert entry.owner_resource_id == a.owner_resource_id
        workspace.reveal(entry.node_id)
        workspace.replace(entry.node_id, "generated " + marker)
        eventually(lambda: workspace.job("cardA").draft == "generated " + marker, "generated to same owner")
        interaction = workspace.interaction()
        assert interaction.value("WINDOW_FOCUS") == (entry.semantic_id,), interaction.raw
        workspace.record("generated-focus", interaction.raw)
        workspace.screenshot("narrow-generated")
        doc = make_document(operations)
        reordered = replace(doc, nodes=(doc.nodes[0], doc.nodes[2], doc.nodes[1]))
        workspace.accepted(main, reordered, "main-reordered")
        next_entry = workspace.session.target_instances(main.target).instance("cardA", "name")
        assert next_entry.node_id == entry.node_id and next_entry.owner_resource_id == entry.owner_resource_id
        assert workspace.interaction().value("WINDOW_FOCUS") == (entry.semantic_id,)
        assert workspace.job("cardA").draft == "generated " + marker
        assert workspace.job("cardB").draft == "cardb cycle 2"
        assert summary.snapshot().accepted_structure_version == 1
        refused = workspace.accepted(main, doc, "stale-structure", base=1, terminal="REJECTED")
        assert refused.reason == "structure_version_conflict"
        assert main.snapshot().accepted_structure_version == 2
        baseline = main.history_state()
        assert baseline.can_undo
        undo = main.history_action("UI_DOC_UNDO", baseline)
        assert main.wait_for_candidate(undo.ticket()).terminal_state == "ACCEPTED"
        assert structure_from_snapshot(main.snapshot()).nodes[1].key == "cardA"
        redo = main.history_action("UI_DOC_REDO", main.history_state())
        assert main.wait_for_candidate(redo.ticket()).terminal_state == "ACCEPTED"
        accepted = structure_from_snapshot(main.snapshot())
        assert accepted.nodes[1].key == "cardB"
        workspace.record("history", {"undo": asdict(undo), "redo": asdict(redo),
                                    "readback": asdict(main.history_state())})

        # Real Linux save proof is executed via the same visible window's
        # document actions with the supplied absolute startup file.
        workspace.press_close_prompt()
        workspace.click(436)
        workspace.line(r"^PRESET_UI_CLOSE cancel$")
        assert not docpath.exists()
        assert main.snapshot().accepted_structure_version == 4 and summary.snapshot().accepted_structure_version == 1
        assert workspace.job("cardA").draft == "generated " + marker
        field = workspace.session.target_instances(main.target).instance("cardA", "name")
        workspace.reveal(field.node_id)
        workspace.replace(field.node_id, "after close " + marker)
        eventually(lambda: workspace.job("cardA").draft == "after close " + marker, "native edit after cancelling close")
        workspace.applied("cardB", "EDIT_DRAFT_TEXT", "public after close")
        assert workspace.job("cardA").draft == "after close " + marker
        assert workspace.job("cardB").draft == "public after close"
        workspace.wheel("up", 16)
        workspace.click(1903)
        eventually(lambda: "node=424 kind=1 " in workspace.latest_scene(), "summary again accepted")
        summary_path = app / "summarylinux.cjgui"
        occupied = app / "occupiedlinux.cjgui"
        occupied.write_text("existing bytes")
        # Identify the native field and third control on the scoped path
        # row. For this compact summary they are on the same visible row.
        path_node, save_as_node = workspace.path_row()
        workspace.click(save_as_node)
        workspace.line(r"^PRESET_UI_DOCUMENT .*applied=false reason=ui_document_path_empty ")
        workspace.replace(path_node, occupied.name)
        workspace.click(save_as_node)
        workspace.line(r"^PRESET_UI_DOCUMENT .*applied=false reason=ui_document_save_as_target_exists ")
        assert occupied.read_text() == "existing bytes"
        workspace.replace(path_node, summary_path.name)
        workspace.click(save_as_node)
        workspace.line(r"^PRESET_UI_DOCUMENT .*applied=true reason=saved_as ")
        assert summary_path.is_file()
        summary_saved = read_ui_document(summary_path)
        assert summary_saved.structure_document().nodes[1].key == "summary-check"
        (args.evidence / "summarylinux.cjgui").write_bytes(summary_path.read_bytes())
        workspace.screenshot("relative-save")

        workspace.wheel("up", 12)
        workspace.click(1902)
        eventually(lambda: "node=420 kind=1 " in workspace.latest_scene(), "main document visible")
        workspace.press_close_prompt()
        workspace.click(434)
        workspace.line(r"^PRESET_UI_CLOSE save_all=done closing$")
        workspace.close(send=False)
        saved = read_ui_document(docpath)
        assert operations.same_structure(saved.structure_document().nodes, accepted.nodes)
        workspace.record("saved", {"main": saved.to_dict(), "summary": summary_saved.to_dict()})

        reopened = MixedWorkspace(x11, app, "reopened", docpath, operations)
        eventually(lambda: reopened.main.snapshot().accepted_structure_version > 0,
                   "normal startup accepted the saved document")
        assert reopened.main.target != main.target
        current = structure_from_snapshot(reopened.main.snapshot())
        assert operations.same_structure(current.nodes, saved.structure_document().nodes)
        assert "path=" + str(docpath) in reopened.log.read_text()
        try:
            operations.GeneratedUiTargetSession(reopened.session, main.target).snapshot()
        except operations.GeneratedUiRemoteError as error:
            assert error.code == "unknown_target", error
        else:
            raise AssertionError("old endpoint target addressed the new process")
        reopened.record("reopened-snapshot", asdict(reopened.main.snapshot()))
        reopened.screenshot("saved-structure")
        reopened.close()
    finally:
        x11.cleanup()


def main():
    parser = ArgumentParser(description=__doc__)
    for path in ("sdk", "preview", "toolchain", "tools", "evidence"):
        parser.add_argument(path, type=lambda path: Path(path).resolve())
    parser.add_argument("--display", default=94, type=int)
    parser.add_argument("--mixed-only", action="store_true", help="exercise just the mixed-workspace chain")
    args = parser.parse_args()
    try:
        run(args)
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
