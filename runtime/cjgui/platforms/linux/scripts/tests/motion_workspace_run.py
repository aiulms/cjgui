#!/usr/bin/env python3
"""Measure and exercise the extracted SDK's ordinary Linux motion consumer."""
from argparse import ArgumentParser
from pathlib import Path
import json
import os
import re
import subprocess
import sys
import time

from mixed_workspace_run import X11, eventually


class MotionWindow:
    title = "CJGUI · 持续动效"
    monitor = "CJGUI · 巡检连接"

    def __init__(self, x11, app, particles, check_batch=True, discover=True):
        from client import SharedOperationClient

        self.x11 = x11
        command = [app / "run.sh", "run", "--", "--particles", str(particles)]
        if check_batch and particles > 0:
            command += ["--check-batch"]
        self.process, self.log = x11.spawn(command, "motion", env=x11.sdk_env, cwd=app)
        descriptor = self.line(r"^EXT_MOTION_READY DESCRIPTOR_PATH (.+)$", seconds=25)[1]
        self.descriptor = Path(descriptor)
        x11.descriptors.append(self.descriptor)
        self.client = SharedOperationClient.from_descriptor(self.descriptor)
        self.pid = json.loads(self.line(r"^CJGUI_LINUX_RUN (.*)$")[1])["pid"]
        self.window_id = self.window()[1]
        if discover:
            self.owner_id = self.find_owner()
            self.target = eventually(self.find_target, "live motion-note target")

    def line(self, pattern, *, start=0, seconds=8):
        return eventually(lambda: re.search(pattern, self.log.read_text(errors="replace")[start:], re.M),
                          pattern, seconds=seconds)

    def find_owner(self):
        snapshot = self.client.get_context()
        declared = {row[0] for row in snapshot.values("FIELD") if row[1] == "draft_note"}
        assert len(declared) == 1, snapshot.raw
        return int(declared.pop())

    def find_target(self):
        catalog = self.client.get_window_targets()
        assert catalog.kind == "WINDOW_TARGETS", catalog.raw
        targets = catalog.values("WINDOW_TARGET")
        for row in targets:
            if any(node[0] == "motion-note" for node in
                   self.client.get_window_context(row[0]).values("WINDOW_NODE")):
                return row[0]
        return None

    def fields(self):
        snapshot = self.client.get_context([self.owner_id])
        assert snapshot.kind == "SNAPSHOT", snapshot.raw
        data = {}
        for row in snapshot.values("FIELD"):
            if int(row[0]) != self.owner_id:
                continue
            name, kind = row[1:3]
            if kind == "STRING":
                data[name] = "" if row[4] == "-" else bytes.fromhex(row[4]).decode()
            elif kind == "INTEGER":
                data[name] = int(row[3])
            elif kind == "BOOLEAN":
                data[name] = row[3] in ("1", "true")
        return data

    def invoke(self, action, arguments=(), expected=None, target=True, applied=True):
        if expected is None:
            expected = self.fields()["version"]
        response = self.client.invoke(expected, action, [self.owner_id] if target else [], arguments)
        assert response.kind == "RESULT" and response.boolean("APPLIED") == applied, response.raw
        return response

    def window(self):
        return eventually(lambda: self.x11.find(self.title), self.title)

    def semantic_point(self, semantic):
        response = self.client.get_window_context(self.target)
        assert response.kind == "SNAPSHOT", response.raw
        node = next(row for row in response.values("WINDOW_NODE") if row[0] == semantic)
        # WINDOW_NODE's common projection exposes identity. Layout from the
        # native accepted packet determines the same XTest hit coordinates.
        x0, y0, _, _ = map(int, self.window().groups()[1:])
        x, y, w, h, cx, cy, cw, ch = self.geometry(node[1])
        left, top, right, bottom = max(x, cx), max(y, cy), min(x + w, cx + cw), min(y + h, cy + ch)
        if right <= left or bottom <= top:
            raise ValueError(f"{semantic} is outside the accepted aperture")
        return x0 + (left + right) // 2, y0 + (top + bottom) // 2

    def geometry(self, node):
        pattern = (rf"^CJGUI_LINUX_SCENE node={node} kind=\d+ "
                   r"x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+) tx=\S+ ty=\S+ "
                   r"clip=(-?\d+),(-?\d+),(\d+),(\d+) ")
        matches = list(re.finditer(pattern, self.log.read_text(errors="replace"), re.M))
        if not matches:
            raise ValueError(f"No native geometry for {node}")
        return tuple(map(int, matches[-1].groups()))

    def click(self, semantic):
        self.x11.native("xutil", "click", *self.semantic_point(semantic))

    def key(self, key):
        self.x11.native("xutil", "key", key)

    def type(self, text):
        self.x11.native("xutil", "type", text)

    def screenshot(self, name):
        self.x11.native("xutil", "shot", self.window()[1], self.x11.directory / f"{name}.ppm")

    def sample(self):
        root = Path("/proc") / str(self.pid)
        ticks = (root / "stat").read_text().rsplit(") ", 1)[1].split()
        memory = re.search(r"^VmRSS:\s+(\d+)", (root / "status").read_text(), re.M)
        return {"time_ns": time.monotonic_ns(), "cpu_ticks": int(ticks[11]) + int(ticks[12]),
                "rss_kib": int(memory[1]), "fd": len(list((root / "fd").iterdir()))}

    def close(self):
        for title in (self.title, self.monitor):
            window = self.x11.find(title)
            if window:
                self.x11.close(window[1])
                eventually(lambda: not self.x11.find(title), f"{title} retired")
        assert self.process.wait(timeout=12) == 0
        assert not self.descriptor.parent.exists()
        assert not (Path("/proc") / str(self.pid)).exists()


class MotionSettingsPeer:
    def __init__(self, x11, initial):
        self.process = subprocess.Popen([x11.tools / "x11-motion-peer", "settings", initial],
            env=x11.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        x11.processes.append(self.process)
        assert self.process.stdout.readline().strip() == "ready"

    def publish(self, value):
        sent = time.monotonic_ns()
        self.process.stdin.write(value + "\n")
        self.process.stdin.flush()
        applied = self.process.stdout.readline().strip()
        assert applied.startswith("published "), applied
        return sent, time.monotonic_ns()


def performance(host, seconds, particles):
    log_offset = len(host.log.read_text())
    warm = []
    start = time.monotonic()
    while time.monotonic() < start + 5:
        warm.append(host.sample())
        time.sleep(0.5)
    if particles > 0:
        # The shared sample rolls at 60 s after its first callback. Keep that
        # whole startup window and use its next complete segment for steady data.
        first = host.line(r"^MOTION_FRAME_SUMMARY .*particles=" + str(particles) + " ",
                          start=log_offset, seconds=75)
        log_offset += first.end()
        warm.append(host.sample())
    before = host.fields()
    samples = []
    public = []
    start = time.monotonic()
    while time.monotonic() < start + seconds:
        samples.append(host.sample())
        if len(samples) % 5 == 1:
            t0 = time.monotonic_ns()
            fields = host.fields()
            finished = time.monotonic_ns()
            progress = host.client.get_window_progress(host.target)
            progress_end = time.monotonic_ns()
            assert progress.kind == "WINDOW_PROGRESS", progress.raw
            public.append({"start_ns": t0, "context_finish_ns": finished, "progress_finish_ns": progress_end,
                           "fields": fields, "progress": progress.raw})
            assert fields == before, (before, fields)
        time.sleep(max(0, min(0.96, start + seconds - time.monotonic())))
    samples.append(host.sample())
    if particles > 0:
        host.line(r"^MOTION_FRAME_SUMMARY .*particles=" + str(particles) + " ", start=log_offset, seconds=16)
    after = host.fields()
    assert after == before
    return {"particles": particles, "cpu_ticks_per_second": os.sysconf("SC_CLK_TCK"),
            "warmup": warm, "stable": samples, "public_readback": public, "before": before, "after": after}


def exercise(host, peer):
    records = {}
    host.x11.native("x11-mixed-peer", "resize", host.window_id, 900, 700)
    eventually(lambda: host.window().group(4, 5) == ("900", "700"), "narrow stage resize")
    host.line(r"^MOTION_GEOMETRY .*window=900x700 ")
    before = host.fields()
    host.x11.native("xutil", "focus", host.window_id)
    host.click("motion-note")
    host.key("Ctrl+a")
    typed = ""
    records["keys"] = []
    for character in "stable input 256":
        start = time.monotonic_ns()
        host.type(character)
        typed += character
        finished_injection = time.monotonic_ns()
        fields = eventually(lambda: (f := host.fields())["draft_note"] == typed and f,
                            "visible draft for " + repr(typed), seconds=5)
        records["keys"].append({"start_ns": start, "injection_return_ns": finished_injection,
                                "finish_ns": time.monotonic_ns(), "value": typed, "owner": fields["version"]})
    assert host.fields()["note"] == before["note"]
    focus = host.client.get_window_interaction(host.target)
    assert focus.value("WINDOW_FOCUS") == ("motion-note",), focus.raw
    records["apply"] = host.invoke("MOTION_APPLY_NOTE").raw
    assert host.fields()["note"] == typed
    host.key("End")
    host.type(" extra")
    eventually(lambda: host.fields()["draft_note"] == typed + " extra", "continued typing on original focus")
    host.click("motion-note-cancel")
    eventually(lambda: host.fields()["draft_note"] == typed, "human canceled")
    records["cancelled"] = host.fields()
    refused = host.invoke("MOTION_SPEED_UP", expected=before["version"], applied=False)
    assert refused.value("REASON") == ("stale_version",), refused.raw
    records["stale"] = refused.raw
    speed = host.fields()["speed"]
    records["speed"] = host.invoke("MOTION_SPEED_UP").raw
    assert host.fields()["speed"] > speed
    viewport_before = host.client.get_window_interaction(host.target)
    scroll_bounds = host.line(r"^MOTION_GEOMETRY .*window=900x700 .* scroll=(-?\d+),(-?\d+),(\d+)x(\d+) ").groups()
    sx, sy, sw, sh = map(int, scroll_bounds)
    root_x, root_y = map(int, host.window().group(2, 3))
    host.x11.native("x11-mixed-peer", "wheel", root_x + sx + sw // 2, root_y + sy + sh // 2, "down", 12)
    def scroll():
        result = host.client.get_window_interaction(host.target)
        return result if any(row[0] == "motion-scroll" and not row[1] == "offset=0"
                             for row in result.values("WINDOW_VIEWPORT")) else None
    scrolled = eventually(scroll, "real list viewport scrolled")
    records["viewport"] = [viewport_before.raw, scrolled.raw]
    # Click a visible X11 row at the center of the independently read viewport.
    host.x11.native("xutil", "click", root_x + sx + sw // 2, root_y + sy + sh // 2)
    records["selected"] = eventually(lambda: (f := host.fields())["selected_lane"] > 0 and f, "window selected a row")
    host.screenshot("motion-256-narrow")
    first_frame = host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX")
    eventually(lambda: host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX") > first_frame + 4,
               "accepted frames continued after row selection")
    host.screenshot("motion-256-narrow-next")

    saved = host.fields()
    for setting in ("unmap", "map", "reduce-on", "reduce-off"):
        start = len(host.log.read_text())
        before = time.monotonic_ns()
        if setting in ("unmap", "map"):
            host.x11.native("x11-motion-peer", setting, host.window_id)
            result = "unmapped" if setting == "unmap" else "restored"
            host.line(r"^CJGUI_LINUX_WINDOW_STATE map=" + result, start=start)
        else:
            peer.publish(setting.removeprefix("reduce-"))
        reduced = setting in ("unmap", "reduce-on")
        host.line(r"^MOTION_RESUME source=reduce reduce=" + ("true" if reduced else "false"),
                  start=start, seconds=12)
        if reduced:
            if setting == "reduce-on":
                def restored_translation():
                    return all(find_latest_translation(host, 9100 + index) ==
                               (40 + (index * 137) % 760, 40 + (index * 53) % 260)
                               for index in (0, 1, 2, 3))
                eventually(restored_translation, "active particle translations returned to declaration")
                host.screenshot("motion-256-reduced")
            initial = host.sample()
            quiet_mark = len(host.log.read_text())
            submitted = host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX")
            time.sleep(2)
            quiet = host.sample()
            after = host.log.read_text()[quiet_mark:]
            end_submitted = host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX")
            assert "LINUX_MOTION_FIRST_TICK " not in after and "MOTION_FRAME_PROGRESS " not in after
            assert end_submitted == submitted, (submitted, end_submitted)
            records[setting] = {"samples": [initial, quiet], "submitted": submitted,
                                "process_alive": host.process.poll() is None}
        else:
            # The host's software sample trace fires on the first callback of
            # a new active segment. Never use a periodic report as first tick.
            node = host.line(r"^LINUX_MOTION_FIRST_TICK (.*)$", start=start, seconds=10)
            records[setting] = {"stimulus_started_ns": before, "observed_ns": time.monotonic_ns(),
                                "first_tick": node[1]}
        assert host.fields() == saved

    toggled = host.invoke("MOTION_TOGGLE")
    assert not host.fields()["enabled"]
    assert host.invoke("MOTION_TOGGLE").boolean("APPLIED") and host.fields()["enabled"]
    records["public_stop"] = toggled.raw
    old = host.target
    records["close_request"] = host.invoke("MOTION_REQUEST_CLOSE").raw
    eventually(lambda: host.x11.find(host.title) is None, "motion window closed")
    old_progress = host.client.get_window_progress(old)
    assert old_progress.value("ERROR") == ("unknown_window_target",), old_progress.raw
    records["retired"] = old_progress.raw
    records["reopen"] = host.invoke("MOTION_REOPEN", target=False).raw
    eventually(lambda: host.x11.find(host.title), "motion reopened")
    host.target = eventually(lambda: reconnect_target(host, old), "new motion target")
    assert host.target != old
    assert host.client.get_window_progress(old).value("ERROR") == ("unknown_window_target",)
    assert host.fields()["note"] == typed
    records["reopened"] = host.client.get_window_progress(host.target).raw
    return records


def reconnect_target(host, old):
    new = host.find_target()
    return new if new != old else None


def find_latest_translation(host, node):
    pattern = rf"^CJGUI_LINUX_SCENE node={node} .*? tx=(-?\d+\.\d+) ty=(-?\d+\.\d+) "
    matches = list(re.finditer(pattern, host.log.read_text(), re.M))
    return tuple(map(float, matches[-1].groups())) if matches else None


def write_settings(file, enabled):
    staging = file.with_suffix(".new")
    staging.write_text(f"[Settings]\ngtk-enable-animations={'true' if enabled else 'false'}\n")
    staging.replace(file)


def verify_configuration(host, file):
    initial = host.fields()
    transitions = []
    for enabled in (False, True):
        mark = len(host.log.read_text())
        start = time.monotonic_ns()
        write_settings(file, enabled)
        fact = host.line(rf"^CJGUI_LINUX_MOTION_FACT seq=\d+ source=config reduce={int(not enabled)}$", start=mark)
        host.line(r"^MOTION_RESUME source=reduce reduce=" + ("false" if enabled else "true"), start=mark)
        if enabled:
            host.line(r"^LINUX_MOTION_FIRST_TICK ", start=mark)
        transitions.append({"enabled": enabled, "start_ns": start, "end_ns": time.monotonic_ns(),
                            "fact": fact[0], "fields": host.fields()})
    assert all(entry["fields"] == initial for entry in transitions)
    return transitions


def verify_environment(host, peer):
    initial = host.fields()
    initial_progress = host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX")
    samples = [peer.publish("on"), peer.publish("off")]
    time.sleep(2)
    log = host.log.read_text()
    assert "source=environment reduce=1" in log and "source=xsettings" not in log
    assert "LINUX_MOTION_FIRST_TICK " not in log and host.fields() == initial
    final_progress = host.client.get_window_progress(host.target).integer("WINDOW_SUBMITTED_FRAME_INDEX")
    assert initial_progress == final_progress
    return {"xsettings_publications": samples, "frame_before": initial_progress, "frame_after": final_progress,
            "fields": initial}


def diagnose(host, peer):
    host.line(r"^LINUX_MOTION_CALLBACK_WORK tick=6 ", seconds=25)
    mark = len(host.log.read_text())
    request = host.client.get_context()
    peer.publish("on")
    host.line(r"^LINUX_MOTION_CANCEL_WORK ", start=mark, seconds=50)
    host.line(r"^MOTION_RESUME source=reduce reduce=true ", start=mark, seconds=15)
    return {"readback": request.raw, "setting": "Gtk/EnableAnimations=0"}


def run(args):
    args.evidence.mkdir(mode=0o700)
    x11 = X11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    x11.sdk_env.update(CJGUI_LINUX_TEXT_STATS="1", CJGUI_LINUX_PRESENT_TRACE="1",
                       CJGUI_LINUX_MOTION_TRACE="1")
    if args.seconds and not args.exercise:
        x11.sdk_env["CJGUI_LINUX_SCENE_TRACE"] = "0"
    if args.policy == "environment":
        x11.sdk_env["CJGUI_LINUX_REDUCE_MOTION"] = "1"
    config = args.evidence / "home/.config/gtk-3.0/settings.ini"
    try:
        x11.start()
        if args.policy == "config":
            config.parent.mkdir(parents=True)
            write_settings(config, True)
            peer = None
        else:
            peer = MotionSettingsPeer(x11, "off")
        host = MotionWindow(x11, args.app, args.particles, not args.skip_batch, discover=not args.diagnostic)
        if args.particles > 0 and args.policy != "environment":
            host.line(r"^MOTION_TICK count=1 ", seconds=15)
        if args.seconds:
            output = performance(host, args.seconds, args.particles)
            (args.evidence / "samples.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
            host.screenshot(f"motion-{args.particles}-default")
        if args.exercise:
            output = exercise(host, peer)
            (args.evidence / "interaction.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
        if args.diagnostic:
            output = diagnose(host, peer)
            (args.evidence / "operation.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
        if args.policy is not None:
            output = verify_configuration(host, config) if args.policy == "config" else verify_environment(host, peer)
            (args.evidence / "policy.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
        host.close()
    finally:
        x11.cleanup()


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    for name in ("app", "tools", "toolchain", "evidence"):
        parser.add_argument(name, type=lambda path: Path(path).resolve())
    parser.add_argument("--display", type=int, default=97)
    parser.add_argument("--particles", type=int, choices=(0, 64, 256), required=True)
    parser.add_argument("--seconds", type=int, choices=(0, 60), default=0)
    parser.add_argument("--exercise", action="store_true")
    parser.add_argument("--diagnostic", action="store_true")
    parser.add_argument("--policy", choices=("environment", "config"))
    parser.add_argument("--skip-batch", action="store_true")
    options = parser.parse_args()
    sys.path.insert(0, str(options.app / "model-tools"))
    run(options)
