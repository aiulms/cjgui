"""Exercise the ordinary packaged consumer through X11 peers and the public client."""
import argparse
import dataclasses
import importlib.util
import json
import os
from pathlib import Path
import sys
import re
import signal
import subprocess
import time

def eventually(check, label, timeout=7):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = check()
        if value:
            return value
        time.sleep(0.025)
    raise AssertionError(label)

def find_pattern(path, pattern):
    return re.search(pattern, path.read_text(errors="replace"), re.MULTILINE)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("evidence", type=Path)
    parser.add_argument("client", type=Path)
    parser.add_argument("--display", type=int, default=94)
    parser.add_argument("--red", action="store_true")
    parser.add_argument("--png", type=Path, help="known-good PNG from the r33 evidence")
    args = parser.parse_args()
    root, app, evidence, public = (x.resolve() for x in (args.root,args.app,args.evidence,args.client))
    evidence.mkdir(mode=0o700)
    blank_home = evidence / "home"
    blank_home.mkdir(mode=0o700)
    spec = importlib.util.spec_from_file_location("client", public)
    client_module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = client_module
    spec.loader.exec_module(client_module)
    display = f":{args.display}"
    xauth = evidence / "xauth"
    xauth.touch(mode=0o600)
    env = {"HOME": str(blank_home), "PATH": "/usr/bin:/bin", "LANG": "C.utf8",
           "DISPLAY": display, "XAUTHORITY": str(xauth), "XDG_RUNTIME_DIR": str(evidence),
           "VK_ICD_FILENAMES": "/usr/share/vulkan/icd.d/lvp_icd.aarch64.json",
           "CJGUI_LINUX_CLIPBOARD_TRACE": "1", "CJGUI_LINUX_ABI_TRACE": "1",
           "CJGUI_LINUX_SCENE_TRACE": "1"}
    children = []
    app_log = evidence / "app.log"

    def spawn(command, label, stdin=None, **kwargs):
        with (evidence / f"{label}.log").open("wb") as log:
            child = subprocess.Popen(command, stdin=stdin, stdout=log, stderr=subprocess.STDOUT, env=env, **kwargs)
        children.append(child)
        return child

    def native(name, *arguments, **kwargs):
        return subprocess.run([root / "bin" / name, *map(str, arguments)], env=env, timeout=6, **kwargs)

    def find_window():
        found = native("xutil", "find", "协作任务板", capture_output=True, text=True)
        return re.search(r"win=(\S+) x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)", found.stdout)

    def app_line(pattern, label=None):
        return eventually(lambda: find_pattern(app_log, pattern), label or pattern)

    def native_input(*parts):
        native("xutil", *parts, check=True)

    def shot(label):
        native_input("shot", window, evidence / f"{label}.ppm")

    def start_drop(label, payload, format="UTF8_STRING", where=None):
        point = where or text_point
        child = spawn([root / "bin" / "xdnd_peer", window, str(point[0]), str(point[1]), format, payload],
                      label, stdin=subprocess.PIPE)
        path = evidence / f"{label}.log"
        request = eventually(lambda: find_pattern(path, r"^REQUEST .*requestor=(\S+).*"), f"selection request {label}")
        return child, path, request[1]

    def reply(drop):
        drop[0].stdin.write(b"r")
        drop[0].stdin.flush()
        return eventually(lambda: find_pattern(drop[1], r"^REPLY .*"), "source sent its selection answer")

    def send(drop, message):
        drop[0].stdin.write(message)
        drop[0].stdin.flush()

    def terminal(drop, expected):
        value = eventually(lambda: find_pattern(drop[1], r"^FINISHED sequence=1 success=(\d+) .*"), "first XdndFinished")
        assert int(value[1]) == expected, (str(drop[1]), value[0])
        return value[0]

    def close_drop(drop):
        send(drop, b"q")
        assert drop[0].wait(2) == 0
        assert len(re.findall(r"^FINISHED ", drop[1].read_text(), re.MULTILINE)) == 1, drop[1]

    def context(label):
        response = client.get_context((8101,), timeout_seconds=3)
        (evidence / f"{label}.txt").write_text(response.raw)
        fields = {entry[1]: entry for entry in response.values("FIELD") if entry[0] == "8101"}
        notes = fields["notes"]
        value = "" if notes[4] == "-" else bytes.fromhex(notes[4]).decode("utf-8")
        assert int(notes[3]) == len(value.encode("utf-8"))
        return response.integer("VERSION"), value

    def receipt(event_id, state, label, *, node=9010, format="text/utf-8", reason=None):
        def read():
            page = client.get_transfer_receipt(session, event_id, timeout_seconds=3)
            if page.receipts and page.receipts[0].state == state:
                return page
            return None
        page = eventually(read, f"public receipt {label} event={event_id} state={state}")
        result, = page.receipts
        assert result.event_id == event_id and result.event_kind in (49, 50), result
        assert result.node_id == node and result.format == format and result.binding_epoch > 0, result
        if reason is not None:
            assert result.reason == reason, result
        (evidence / f"receipt-{label}.json").write_text(json.dumps(dataclasses.asdict(page), indent=2) + "\n")
        return result

    def drop_id(after, node=9010):
        def next_begin():
            log = app_log.read_text(errors="replace")[after:]
            return re.search(rf"^CJGUI_LINUX_TRANSFER_DROP event=(\d+) kind=53 node={node} ", log, re.M)
        return int(eventually(next_begin, f"drop begins at node {node}")[1])

    def node_point(node):
        def line():
            entries = re.findall(
                rf"^CJGUI_LINUX_SCENE node={node} .* clip=(-?\d+),(-?\d+),(\d+),(\d+) ",
                app_log.read_text(errors="replace"), re.M)
            return entries[-1] if entries else None
        left, top, width, height = map(int, eventually(line, f"geometry for node {node}"))
        assert width > 0 and height > 0, (node, left, top, width, height)
        return x + left + width // 2, y + top + height // 2

    def click_node(node):
        native_input("click", *node_point(node))

    def read_clipboard(label, expected=None, format="text"):
        path = evidence / f"clip-{label}.bin"
        with (evidence / f"clip-{label}.log").open("wb") as log:
            native("peer", "read", format, path, "4", check=True, stdout=log)
        data = path.read_bytes()
        if expected is not None:
            assert data == expected, (label, data, expected)
        return data

    try:
        assert not Path(f"/tmp/.X11-unix/X{args.display}").exists(), "X11 display already in use"
        subprocess.run(["xauth", "add", display, ".", os.urandom(16).hex()], env=env, check=True)
        spawn(["Xvfb", display, "-screen", "0", "1280x1024x24", "-auth", str(xauth),
                        "-nolisten", "tcp", "+extension", "XTEST"], "xserver")
        eventually(lambda: native("xutil", "find", "unused label", capture_output=True).stdout == b"FIND none\n", "X11 ready")
        process = spawn([app / "run.sh", "--instance-token", f"linux-transfer-{evidence.name}"], "app", cwd=app)
        cap = app_line(r"^CJGUI_COLLABORATION_READY DESCRIPTOR_PATH (\S+)")
        session = app_line(r"^CJGUI_SCALE_CONSUMER .* session=(\w+)")[1]
        descriptor = Path(cap[1])
        client = client_module.SharedOperationClient.from_descriptor(descriptor)
        before = client.get_context((8101,), timeout_seconds=3)
        (evidence / "public-initial.txt").write_text(before.raw)
        win = eventually(find_window, "ordinary window mapped")
        window, x, y, _, _ = win.groups()
        x, y = int(x), int(y)
        text_point = (x + 100, y + 212) if args.red else node_point(9010)
        png_point = (x + 100, y + 83) if args.red else node_point(9002)
        (evidence / "window.txt").write_text(win[0] + "\n")
        native_input("focus", window)
        native_input("click", *text_point)

        seed_text = "first drag 你好"
        paste_text = "external paste 当前"
        before_seed = app_log.stat().st_size
        seed = start_drop("seed", seed_text)
        if not args.red:
            seed_id = drop_id(before_seed)
            receipt(seed_id, "reading", "seed-reading")
            send(seed, b"d")  # duplicate Drop must never settle twice
        reply(seed)
        terminal(seed, 1)
        app_line(r"^CJGUI_TEXT_OWNER .*kind=50|^CJGUI_TEXT_OWNER kind=50 ")
        close_drop(seed)
        if not args.red:
            assert context("seed-context") == (1, seed_text)
            accepted = receipt(seed_id, "scene_accepted", "seed")
            assert (accepted.owner_version_before, accepted.owner_version_after) == (0, 1)
        (evidence / "seed.input").write_bytes(seed_text.encode())
        (evidence / "paste.input").write_bytes(paste_text.encode())
        # The editor owns the prior clipboard. Queue the paste key while its
        # process is suspended, then make the external peer the X server owner
        # before the app consumes the queued KeyPress and SelectionClear.
        native_input("key", "ctrl+c")
        app_line(r"^CJGUI_LINUX_TRANSFER_COPY .*node=9010")
        os.kill(process.pid, signal.SIGSTOP)
        try:
            native_input("key", "ctrl+v")
            peer = spawn([root / "bin" / "peer", "offer", "text", evidence / "paste.input", "14"], "paste-peer")
            eventually(lambda: find_pattern(evidence / "paste-peer.log", r"^PEER_OFFER "), "clipboard owner available")
        finally:
            os.kill(process.pid, signal.SIGCONT)
        paste = app_line(r"^CJGUI_TEXT_OWNER .*kind=49 .*$")
        if not args.red:
            paste_id = int(re.search(r"event=(\d+)", paste[0])[1])
            accepted = receipt(paste_id, "scene_accepted", "paste")
            assert (accepted.owner_version_before, accepted.owner_version_after) == (1, 2)
            assert context("paste-context") == (2, paste_text)
        native_input("key", "ctrl+c")
        if not args.red:
            app_line(r"^CJGUI_LINUX_TEXT_COPY_PUBLISH event=" + str(paste_id + 1) + r" ")
        copied = read_clipboard("after-paste", None if args.red else paste_text.encode())
        shot("after-paste")
        if args.red:
            print(f"r33 clipboard expected={paste_text.encode().hex()} actual={copied.hex()} match={copied == paste_text.encode()}", flush=True)

        before_a = app_log.stat().st_size
        a = start_drop("timeout-a", "late A 错误")
        if not args.red:
            a_id = drop_id(before_a)
            receipt(a_id, "reading", "a-reading")
        terminal(a, 0)
        if not args.red:
            receipt(a_id, "rejected", "a-timeout", reason="selection_timeout")
            assert context("a-context") == (2, paste_text)
        before_b = app_log.stat().st_size
        b = start_drop("pending-b", "correct B 正文")
        if not args.red:
            b_id = drop_id(before_b)
            b_reading = receipt(b_id, "reading", "b-reading")
        (evidence / "overlap.txt").write_text(f"A.requestor={a[2]} B.requestor={b[2]}\n")
        reply(a)
        if args.red:
            time.sleep(0.16)
        else:
            assert context("b-context-before-reply") == (2, paste_text)
            assert receipt(b_id, "reading", "b-after-a") == b_reading
        pre_b = find_pattern(b[1], r"^FINISHED .*")
        with (evidence / "overlap.txt").open("a") as trace:
            trace.write(f"B terminal before its reply: {pre_b[0] if pre_b else 'none'}\n")
        reply(b)
        terminal(b, 1)
        close_drop(a)
        close_drop(b)
        if not args.red:
            assert context("b-context-after-reply") == (3, "correct B 正文")
            b_accepted = receipt(b_id, "scene_accepted", "b-accepted")
            assert (b_accepted.owner_version_before, b_accepted.owner_version_after) == (2, 3)
            assert pre_b is None
            assert a[2] != b[2]
        native_input("click", *text_point)
        native_input("key", "ctrl+c")
        copied = read_clipboard("after-overlap", None if args.red else "correct B 正文".encode())
        if args.red:
            print(f"r33 overlap early_finished={bool(pre_b)} clipboard={copied.hex()}", flush=True)

        if not args.red:
            oversized = "长" * 201
            (evidence / "owner-reject.input").write_bytes(oversized.encode())
            offset = app_log.stat().st_size
            denied = start_drop("owner-reject", oversized)
            denied_id = drop_id(offset)
            receipt(denied_id, "reading", "owner-reject-reading")
            reply(denied)
            terminal(denied, 0)
            close_drop(denied)
            rejected = receipt(denied_id, "rejected", "owner-reject", reason="notes_too_long")
            assert rejected.owner_attempted and (rejected.owner_version_before, rejected.owner_version_after) == (3, 3)
            assert context("owner-reject-context") == (3, "correct B 正文")

            # Real authorization changes the same notes target while the
            # captured owner version of a drop is still in flight.
            offset = app_log.stat().st_size
            stale_owner = start_drop("stale-owner", "must not overwrite")
            stale_id = drop_id(offset)
            receipt(stale_id, "reading", "stale-owner-reading")
            public_text = "external client 续写"
            update = client.invoke(3, "SET_NOTES", [8101],
                [client_module.SharedOperationArgument.string("notes", public_text)], timeout_seconds=3)
            (evidence / "public-write.txt").write_text(update.raw)
            assert update.boolean("APPLIED") and update.integer("VERSION_AFTER") == 4
            reply(stale_owner)
            terminal(stale_owner, 0)
            close_drop(stale_owner)
            refused = receipt(stale_id, "rejected", "stale-owner", reason="owner_version_changed")
            assert not refused.owner_attempted and context("stale-owner-context") == (4, public_text)
            native_input("key", "ctrl+c")
            read_clipboard("after-public-write", public_text.encode())
            shot("after-public-write")

            offset = app_log.stat().st_size
            no_change = start_drop("same-value", public_text, format="text/plain")
            unchanged_id = drop_id(offset)
            reply(no_change)
            terminal(no_change, 1)
            close_drop(no_change)
            unchanged = receipt(unchanged_id, "scene_accepted", "same-value")
            assert (unchanged.owner_version_before, unchanged.owner_version_after) == (4, 4)

            # Remove the actual receiver and re-add it before a delayed
            # response. Its semantic id is reused with a fresh binding epoch.
            offset = app_log.stat().st_size
            stale_binding = start_drop("stale-binding", "must not hit replacement")
            stale_binding_id = drop_id(offset)
            old = receipt(stale_binding_id, "reading", "binding-reading")
            click_node(9011)
            eventually(lambda: not any(row[0] == "collaboration-text-target" for row in
                client.get_context((8101,), timeout_seconds=3).values("WINDOW_NODE")), "target removed")
            click_node(9011)
            eventually(lambda: any(row[0] == "collaboration-text-target" for row in
                client.get_context((8101,), timeout_seconds=3).values("WINDOW_NODE")), "target restored")
            reply(stale_binding)
            terminal(stale_binding, 0)
            close_drop(stale_binding)
            cancelled = receipt(stale_binding_id, "cancelled", "stale-binding", reason="stale_target")
            assert old.binding_epoch == cancelled.binding_epoch and not cancelled.owner_attempted
            assert context("stale-binding-context") == (4, public_text)

            offset = app_log.stat().st_size
            live = start_drop("replacement-binding", "human drop 新绑定")
            live_id = drop_id(offset)
            reply(live)
            terminal(live, 1)
            close_drop(live)
            replacement = receipt(live_id, "scene_accepted", "new-binding")
            assert replacement.binding_epoch != old.binding_epoch
            assert context("new-binding-context") == (5, "human drop 新绑定")

            # A damaged PNG has a valid file URI and reaches native decoding;
            # the same Xdnd completion gate still reports failure.
            bad_png = (evidence / "corrupt.png")
            bad_png.write_bytes(b"\x89PNG\r\n\x1a\n" + b"broken")
            offset = app_log.stat().st_size
            corrupt = start_drop("corrupt-png", bad_png.as_uri() + "\r\n",
                                 format="text/uri-list", where=png_point)
            corrupt_id = drop_id(offset, 9002)
            reply(corrupt)
            terminal(corrupt, 0)
            close_drop(corrupt)
            failed_png = receipt(corrupt_id, "rejected", "corrupt-png", node=9002, format="image/png")
            assert not failed_png.owner_attempted and failed_png.reason.startswith("png_")

            if args.png is None:
                raise AssertionError("green run needs a PNG input")
            offset = app_log.stat().st_size
            png = start_drop("png", args.png.resolve().as_uri() + "\r\n",
                             format="text/uri-list", where=png_point)
            png_id = drop_id(offset, 9002)
            receipt(png_id, "reading", "png-reading", node=9002, format="image/png")
            reply(png)
            terminal(png, 1)
            close_drop(png)
            p = receipt(png_id, "scene_accepted", "png", node=9002, format="image/png")
            assert p.owner_attempted and (p.owner_version_before, p.owner_version_after) == (0, 1)
            shot("after-png")
            # Ordinary PNG source still exports exactly the encoded input.
            click_node(9003)
            native_input("key", "ctrl+c")
            read_clipboard("png", args.png.read_bytes(), "png")
            assert context("after-png-context") == (5, "human drop 新绑定")

            offset = app_log.stat().st_size
            closing = start_drop("close-pending", "must not survive close")
            closing_id = drop_id(offset)
            receipt(closing_id, "reading", "closing-reading")
        after = client.get_context((8101,), timeout_seconds=3)
        (evidence / "public-final.txt").write_text(after.raw)
        native("xdnd_peer", window, "close", check=True)
        assert process.wait(8) == 0, "ordinary WM_DELETE_WINDOW exit"
        if not args.red:
            terminal(closing, 0)
            reply(closing)
            close_drop(closing)
        assert not descriptor.exists(), "descriptor survived normal close"
        assert find_window() is None, "application window survived normal close"
        print("NORMAL_CLOSE exit=0 descriptor=removed window=gone", flush=True)
        if not args.red:
            print("PASS clipboard owner race, Xdnd identity and exactly-once terminal, owner rules, public CAS, "
                  "receiver replacement, PNG decode and export", flush=True)
    finally:
        for child in reversed(children):
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=2)
        for line in app_log.read_text(errors="replace").splitlines() if app_log.exists() else ():
            match = re.search(r"((?:/tmp/tmpDir)\w+)/connection\.cjgui", line)
            if match:
                owned = Path(match[1])
                if owned.is_dir() and owned.stat().st_uid == os.getuid():
                    for name in ("connection.cjgui", "shared-operation.sock"):
                        (owned / name).unlink(missing_ok=True)
                    owned.rmdir()

if __name__ == "__main__":
    main()
