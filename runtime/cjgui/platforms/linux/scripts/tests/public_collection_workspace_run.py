#!/usr/bin/env python3
"""Exercise public collection discovery and owner operations in a Linux X11 app.

The app, client and private Xvfb are explicit inputs. The consumer learns the
catalog only through context-summary/collection-index and the bundled public
client; fixture bytes are not read as an oracle until the public chain ends.
"""
from argparse import ArgumentParser
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

from mixed_workspace_run import SCENE, X11, eventually


def json_entry(payload, name):
    return next((entry for entry in payload.get("entries", [])
                 if entry.get("name") == name), None)


def decode_value(value):
    if value == "-":
        return ""
    return bytes.fromhex(value).decode("utf-8")


class PublicCollectionWorkspace:
    def __init__(self, args):
        self.args = args
        self.out = args.evidence
        self.out.mkdir(parents=True, exist_ok=False)
        self.x11 = X11(args.tools, self.out, f":{args.display}", args.toolchain)
        self.project = self.out / "External Workspace"
        self.log = None
        self.process = None
        self.descriptor = None
        self.pid = None
        self.probes = []

    def save(self, name, payload):
        path = self.out / f"{name}.json"
        path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n")
        return path

    def client(self, *argv, expect=0):
        result = subprocess.run([sys.executable, str(self.args.client), str(self.descriptor),
                                 "--json", *map(str, argv)], capture_output=True, text=True,
                                timeout=25, env=self.x11.env)
        try:
            payload = json.loads(result.stdout)
        except json.JSONDecodeError as exc:
            raise AssertionError(f"public client emitted invalid JSON for {argv}: "
                                 f"rc={result.returncode}, stdout={result.stdout!r}, "
                                 f"stderr={result.stderr!r}") from exc
        self.probes.append({"argv": list(map(str, argv)), "exit_code": result.returncode})
        if expect is not None and result.returncode != expect:
            raise AssertionError(f"public client {argv!r} returned {result.returncode}, expected "
                                 f"{expect}: {payload}")
        return result.returncode, payload

    def launch(self):
        template = self.args.app / "prototype-templates/assets-list"
        if not template.is_dir():
            raise FileNotFoundError(f"asset-list fixture is not in the selected SDK: {template}")
        shutil.copytree(template, self.project)
        if not (self.project / "data/records.json").is_file():
            raise FileNotFoundError(f"asset-list records missing in {self.project}")

        os.environ["XAUTHORITY"] = self.x11.env["XAUTHORITY"]
        self.x11.start()
        self.process, self.log = self.x11.spawn(
            [self.args.app / "run.sh", "run", "--", "--project", self.project,
             "--collaboration"], "public-asset-list", env=self.x11.sdk_env, cwd=self.args.app)
        pattern = r"^CJGUI_PROTOTYPE_(?:HOST|WORKSPACE)_DESCRIPTOR (.+/connection\.cjgui)$"
        match = eventually(lambda: re.search(pattern, self.log.read_text(errors="replace"), re.M),
                          "asset-list descriptor", seconds=30)
        self.descriptor = Path(match[1])
        self.x11.descriptors.append(self.descriptor)
        ready = re.search(r"^CJGUI_LINUX_RUN (.*)$", self.log.read_text(errors="replace"), re.M)
        if ready:
            self.pid = int(json.loads(ready[1])["pid"])
        self.save("identity", {"descriptor": str(self.descriptor), "pid": self.pid,
                                "app": str(self.args.app), "client": str(self.args.client)})

    def summary(self):
        return self.client("context-summary")[1]

    def get(self, resource=None):
        argv = ["get"] + (["--target", resource] if resource is not None else [])
        return self.client(*argv)[1]

    def context_version(self, payload=None):
        payload = payload or self.get()
        entry = json_entry(payload, "VERSION")
        values = (entry or {}).get("values") or []
        if not values:
            raise AssertionError(f"public GET omitted current VERSION: {payload}")
        return int(values[0])

    def generated_fields(self):
        return self.client("generated-fields")[1]

    def generated_field(self, payload, name):
        for entry in payload.get("entries", []):
            if entry.get("name") != "FIELD":
                continue
            values = entry.get("values") or []
            if not values or values[0] != name:
                continue
            pairs = dict(zip(values[2::2], values[3::2]))
            return {"name": name, "target": pairs.get("TARGET"),
                    "draft": decode_value(pairs.get("DRAFT_HEX", "-")),
                    "applied": decode_value(pairs.get("APPLIED_HEX", "-")),
                    "version": pairs.get("VERSION"), "field_version": pairs.get("FIELD_VERSION")}
        return None

    def generated_form(self, payload):
        entry = json_entry(payload, "FORM_STATE")
        values = (entry or {}).get("values") or []
        pairs = dict(zip(values[::2], values[1::2]))
        return {"target": pairs.get("TARGET"), "version": pairs.get("VERSION"),
                "draft_version": pairs.get("DRAFT_VERSION"),
                "applied_version": pairs.get("APPLIED_VERSION")}

    def state_fingerprint(self):
        context = self.get()
        fields = self.generated_fields()
        field_values = {}
        for name in ("title", "quantity", "enabled", "note"):
            item = self.generated_field(fields, name)
            if item:
                field_values[name] = (item["draft"], item["applied"], item["version"])
        interaction_rc, interaction = self.client("window-interaction", expect=None)
        focus_observation = "available"
        if interaction_rc != 0:
            refusal = json_entry(interaction, "ERROR")
            reason = (refusal or {}).get("values") or []
            if reason != ["unauthorized_action"]:
                raise AssertionError(f"window interaction read failed unexpectedly: {interaction}")
            focus_observation = "not_exposed:unauthorized_action"
        collection = json_entry(context, "WINDOW_COLLECTION")
        return {"context_version": self.context_version(context),
                "collection": (collection or {}).get("values"),
                "window_node_count": sum(1 for item in context.get("entries", [])
                                          if item.get("name") == "WINDOW_NODE"),
                "form": self.generated_form(fields), "fields": field_values,
                "interaction": interaction, "focus_observation": focus_observation}

    def invoke(self, action, version, owner=None, *arguments, expect=0):
        target_args = ["--target", owner] if owner is not None else []
        return self.client("invoke", version, action, *target_args,
                           *[item for arg in arguments for item in ("--arg", arg)], expect=expect)

    def cleanup(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)
        # x11.spawn returns a log Path; the X11 driver owns process cleanup.
        self.x11.cleanup()
        self.save("public-client-probes", self.probes)

    def execute(self):
        self.launch()
        # Record the public client's own help, then discover through public context.
        help_result = subprocess.run([sys.executable, str(self.args.client), "--help"],
                                     capture_output=True, text=True, timeout=15)
        (self.out / "client-help.txt").write_text(help_result.stdout + help_result.stderr,
                                                  encoding="utf-8")
        if help_result.returncode != 0:
            raise AssertionError("public client --help failed")

        summary = self.summary()
        self.save("summary-before", summary)
        catalogs = summary.get("collection_indexes") or []
        if len(catalogs) != 1:
            raise AssertionError(f"expected one discoverable collection index: {catalogs}")
        declaration = catalogs[0]
        catalog_id = int(declaration["resource_id"])
        whole_count = int(declaration["total_count"])
        start, end = int(declaration["materialized_start"]), int(declaration["materialized_end"])
        if not 0 <= start < end < whole_count:
            raise AssertionError(f"fixture must expose off-screen rows: {declaration}")
        catalog_decl = (summary.get("window") or {}).get("collections") or []
        if len(catalog_decl) != 1 or str(catalog_decl[0].get("catalog_resource_id")) != str(catalog_id):
            raise AssertionError(f"window collection does not link to discovered index: {catalog_decl}")

        before = self.state_fingerprint()
        self.save("public-state-before", before)
        paged_rc, paged = self.client("collection-index", catalog_id, "--segment-bytes", 2048,
                                      "--raw-text")
        self.save("collection-paged", paged)
        idx = paged.get("index") or {}
        rows = idx.get("rows") or []
        if (paged_rc != 0 or paged.get("outcome") != "complete" or
                int(paged.get("segments", 0)) < 2 or len(rows) != whole_count):
            raise AssertionError(f"bounded paged catalog incomplete: {paged}")
        if len({row["key"] for row in rows}) != whole_count:
            raise AssertionError("collection public keys are not stable and unique")
        if any(not row.get("name") or not row.get("association") for row in rows):
            raise AssertionError("collection row omitted its public name or acting-owner association")
        offscreen = paged.get("offscreen") or {}
        if not offscreen.get("known") or not offscreen.get("keys"):
            raise AssertionError(f"public collection did not identify screen-out rows: {offscreen}")

        max_bytes = 1024
        limited_rc, limited = self.client("collection-index", catalog_id, "--segment-bytes", 2048,
                                          "--max-bytes", max_bytes, "--raw-text")
        self.save("collection-budget", limited)
        if (limited_rc != 0 or limited.get("outcome") != "limited" or
                limited.get("reason") != "byte_budget_limited" or
                int(limited.get("bytes_read", max_bytes + 1)) > max_bytes or
                not limited.get("has_more") or not limited.get("next_read")):
            raise AssertionError(f"bounded read exceeded/failed to report its budget: {limited}")

        one_rc, one = self.client("collection-index", catalog_id, "--segment-bytes", 32768,
                                  "--raw-text")
        self.save("collection-single", one)
        if (one_rc != 0 or one.get("outcome") != "complete" or
                one.get("text") != paged.get("text") or one.get("version") != paged.get("version")):
            raise AssertionError("same-version one-segment and paged bytes differ")
        initial_catalog_version = int(paged["version"])

        after_read = self.state_fingerprint()
        self.save("public-state-after-read", after_read)
        if after_read != before:
            raise AssertionError("public reads changed selection, scroll, focus or owner draft state")

        selected_key = str(declaration.get("selected_key"))
        candidates = [row for row in rows if row["key"] in (offscreen.get("keys") or [])
                      and row["key"] != selected_key
                      and not start <= int(row["index"]) < end]
        if not candidates:
            raise AssertionError(f"no public off-screen object was found: {offscreen}")
        selected = candidates[len(candidates) // 2]
        acting_owner = str(selected["association"])

        # SELECT_RECORD is a collection-level action with no target. Use the
        # current public context version. The stale-version E counterexamples
        # are registered separately and are not replayed in this normal chain.
        rc_select, select = self.invoke("SELECT_RECORD", self.context_version(), None,
                                        f"key=STRING:{selected['key']}")
        self.save("select-offscreen", {"row": selected, "exit_code": rc_select, "response": select})
        if rc_select != 0:
            raise AssertionError(f"current-version public selection failed: {select}")
        selected_summary = self.summary()
        selected_collections = (selected_summary.get("window") or {}).get("collections") or []
        if len(selected_collections) != 1 or selected_collections[0].get("selected_key") != selected["key"]:
            raise AssertionError(f"public window collection did not read back the selected key: "
                                 f"{selected_collections}")
        self.save("summary-after-select", selected_summary)
        fields = self.generated_fields()
        form = self.generated_form(fields)
        if str(form.get("target")) != acting_owner:
            raise AssertionError(f"row's public association is not the selected form owner: "
                                 f"form={form}, row={selected}")
        note = self.generated_field(fields, "note")
        title_field = self.generated_field(fields, "title")
        if not note or not title_field or title_field.get("applied") != selected["name"]:
            raise AssertionError(f"selected row/owner fields did not read back: form={form}, "
                                 f"note={note}, title={title_field}")
        applied_note = note["applied"]
        marker = "LINUX-COLLECTION-DRAFT"
        rc_edit, edited = self.invoke("EDIT_DRAFT_TEXT", self.context_version(), acting_owner,
                                      "field=STRING:note", f"text=STRING:{marker}")
        self.save("edit-draft", {"exit_code": rc_edit, "response": edited})
        edited_fields = self.generated_fields()
        edited_note = self.generated_field(edited_fields, "note")
        edited_form = self.generated_form(edited_fields)
        if (rc_edit != 0 or not edited_note or edited_note["draft"] != marker or
                edited_note["applied"] != applied_note or
                str(edited_form.get("target")) != acting_owner):
            raise AssertionError(f"public edit did not keep its draft on the selected owner: "
                                 f"field={edited_note}, form={edited_form}")

        rc_cancel, canceled = self.invoke("CANCEL_DRAFT", self.context_version(), acting_owner)
        self.save("cancel-draft", {"exit_code": rc_cancel, "response": canceled})
        canceled_fields = self.generated_fields()
        canceled_note = self.generated_field(canceled_fields, "note")
        canceled_form = self.generated_form(canceled_fields)
        if (rc_cancel != 0 or not canceled_note or canceled_note["draft"] != applied_note or
                canceled_note["applied"] != applied_note or
                str(canceled_form.get("target")) != acting_owner):
            raise AssertionError(f"Cancel did not restore the applied owner value: "
                                 f"field={canceled_note}, form={canceled_form}")

        rc_edit2, edited2 = self.invoke("EDIT_DRAFT_TEXT", self.context_version(), acting_owner,
                                        "field=STRING:note", f"text=STRING:{marker}")
        rc_apply, applied_result = self.invoke("APPLY_DRAFT", self.context_version(), acting_owner)
        applied_fields = self.generated_fields()
        after_apply = self.generated_field(applied_fields, "note")
        applied_form = self.generated_form(applied_fields)
        if (rc_edit2 != 0 or rc_apply != 0 or not after_apply or
                after_apply["draft"] != marker or after_apply["applied"] != marker or
                str(applied_form.get("target")) != acting_owner):
            raise AssertionError(f"Apply did not commit the public draft to the same owner: "
                                 f"field={after_apply}, form={applied_form}")
        self.save("apply-draft", {"edit_exit_code": rc_edit2, "apply_exit_code": rc_apply,
                                  "response": applied_result, "field": after_apply})

        # Continue the same owner session through physical XTest input. The
        # selected form field is located through its public window projection;
        # the scene trace supplies only the current visible hit rectangle.
        instances = self.client("generated-instances")[1]
        self.save("generated-instances-for-xtest", instances)
        field_nodes = []
        for entry in instances.get("entries", []):
            if entry.get("name") != "INSTANCE":
                continue
            values = entry.get("values") or []
            tokens = dict(token.split("=", 1) for token in values[1:] if "=" in token)
            if tokens.get("field") == "note" and tokens.get("visible") == "1":
                field_nodes.append(int(tokens["id"]))
        if len(field_nodes) != 1:
            raise AssertionError(f"public generated instances did not identify one visible note field: "
                                 f"{instances}")
        title = "资产库"
        window = eventually(lambda: self.x11.find(title), "asset list window", seconds=10)
        root_x, root_y, width, height = map(int, window.groups()[1:])

        def visible_field_center():
            for match in reversed(list(SCENE.finditer(self.log.read_text(errors="replace")))):
                if int(match[1]) == field_nodes[0] and match[13] == "1":
                    x, y, w, h = map(int, match.group(3, 4, 5, 6))
                    cx, cy, cw, ch = map(int, match.group(9, 10, 11, 12))
                    left, top = max(x, cx, 0), max(y, cy, 0)
                    right, bottom = min(x + w, cx + cw, width), min(y + h, cy + ch, height)
                    if left < right and top < bottom:
                        return root_x + (left + right) // 2, root_y + (top + bottom) // 2
            return None

        point = eventually(visible_field_center, "visible note input field")
        self.save("xtest-input-plan", {"window": window[0], "field_node": field_nodes[0],
                                        "point": point})
        input_trace = []
        for argv in (("focus", window[1]), ("click", *point), ("key", "ctrl+a"),
                     ("type", "XTEST"), ("key", "minus"),
                     ("type", "CONTINUATION")):
            result = self.x11.native("xutil", *argv)
            input_trace.append({"argv": list(argv), "stdout": result.stdout.decode(errors="replace"),
                                "stderr": result.stderr.decode(errors="replace"),
                                "returncode": result.returncode})
        self.save("xtest-input-trace", input_trace)

        def read_human_draft():
            current = self.generated_field(self.generated_fields(), "note")
            return current if current and current.get("draft") == "XTEST-CONTINUATION" else None

        human_draft = eventually(read_human_draft, "XTest draft readback")
        self.save("xtest-owner-draft", {"field": "note", "draft": human_draft,
                                        "node_id": field_nodes[0], "point": point})
        rc_human_apply, human_apply = self.invoke("APPLY_DRAFT", self.context_version(), acting_owner)
        human_fields = self.generated_fields()
        after_human_apply = self.generated_field(human_fields, "note")
        human_form = self.generated_form(human_fields)
        if (rc_human_apply != 0 or not after_human_apply or
                after_human_apply.get("applied") != "XTEST-CONTINUATION" or
                str(human_form.get("target")) != acting_owner):
            raise AssertionError(f"XTest input did not continue through the same owner: "
                                 f"field={after_human_apply}, form={human_form}")
        self.save("xtest-apply", {"exit_code": rc_human_apply, "response": human_apply})

        # Exercise real XTest wheel input through the normal window and compare
        # the public materialized interval/catalog version to the owner state.
        before_scroll_summary = self.summary()
        self.save("summary-before-scroll", before_scroll_summary)
        before_scroll_catalogs = before_scroll_summary.get("collection_indexes") or []
        if len(before_scroll_catalogs) != 1:
            raise AssertionError(f"catalog missing before scroll: {before_scroll_catalogs}")
        scroll_basis_version = int(before_scroll_catalogs[0]["version"])
        scroll_basis_interval = (int(before_scroll_catalogs[0]["materialized_start"]),
                                 int(before_scroll_catalogs[0]["materialized_end"]))
        before_scroll_state = self.state_fingerprint()
        self.save("public-state-before-scroll", before_scroll_state)
        wheel = self.x11.native("x11-mixed-peer", "wheel", root_x + 130, root_y + 240,
                                "down", 6)
        time.sleep(0.8)
        self.save("xtest-wheel", {"window": window[0], "wheel_stdout": wheel.stdout.decode(
            errors="replace"), "mechanism": "private Xvfb XTest wheel through normal window"})
        scrolled_summary = self.summary()
        self.save("summary-after-scroll", scrolled_summary)
        next_catalogs = scrolled_summary.get("collection_indexes") or []
        if len(next_catalogs) != 1:
            raise AssertionError(f"catalog disappeared after wheel: {next_catalogs}")
        new_catalog_version = int(next_catalogs[0]["version"])
        new_start, new_end = (int(next_catalogs[0]["materialized_start"]),
                              int(next_catalogs[0]["materialized_end"]))
        after_scroll_state = self.state_fingerprint()
        self.save("public-state-after-scroll", after_scroll_state)
        unchanged_business = (after_scroll_state["form"] == before_scroll_state["form"] and
                              after_scroll_state["fields"] == before_scroll_state["fields"])
        if (new_catalog_version <= scroll_basis_version or
                (new_start, new_end) == scroll_basis_interval):
            raise AssertionError("XTest wheel did not move the materialized catalog projection")
        if not unchanged_business:
            raise AssertionError("wheel changed collection owner/business state")

        # A continuation pinned to the old catalog version must be rejected by
        # the public READ_RANGE path with an explicit version conflict.
        refusal_rc, refusal = self.client("read-range", catalog_id, 0, 64, scroll_basis_version,
                                          expect=4)
        self.save("old-version-continuation", {"exit_code": refusal_rc, "response": refusal})
        reason = json_entry(refusal, "REASON")
        if not reason or (reason.get("values") or [None])[0] != "version_conflict":
            raise AssertionError(f"old catalog continuation was not named version_conflict: {refusal}")

        self.save("result", {"status": "passed", "catalog_resource": catalog_id,
                              "owner_resource": acting_owner, "offscreen_key": selected["key"],
                              "initial_catalog_version": initial_catalog_version,
                              "pre_scroll_catalog_version": scroll_basis_version,
                              "new_catalog_version": new_catalog_version,
                              "materialized_before": list(scroll_basis_interval),
                              "materialized_after": [new_start, new_end],
                              "owner_state_unchanged_by_scroll": unchanged_business})

        closes = []
        for title in ("资产库",):
            live = self.x11.find(title)
            if live:
                self.x11.close(live[1])
                closes.append(title)
                eventually(lambda title=title: not self.x11.find(title),
                          f"ordinary close of {title}", seconds=10)
        exit_code = self.process.wait(timeout=15)
        if exit_code != 0:
            raise AssertionError(f"asset-list app did not exit normally after window close: {exit_code}")
        self.save("normal-close", {"windows_closed": closes, "exit_code": exit_code,
                                   "descriptor_exists": self.descriptor.exists()})


def parse_args():
    parser = ArgumentParser(description=__doc__)
    for name in ("app", "toolchain", "tools", "evidence"):
        parser.add_argument(name, type=Path,
                            help={"app": "built package-extracted prototype app",
                                  "toolchain": "selected Cangjie toolchain",
                                  "tools": "Linux native test tools directory",
                                  "evidence": "new private evidence directory"}[name])
    parser.add_argument("--client", type=Path,
                        help="same-SDK public client; defaults to APP/model-tools/client.py")
    parser.add_argument("--display", type=int, default=98, help="unused private X display number")
    return parser.parse_args()


def main():
    args = parse_args()
    args.app = args.app.resolve()
    args.client = (args.client or args.app / "model-tools/client.py").resolve()
    args.tools = args.tools.resolve()
    args.toolchain = args.toolchain.resolve()
    args.evidence = args.evidence.resolve()
    runner = PublicCollectionWorkspace(args)
    try:
        runner.execute()
    except Exception as exc:
        runner.save("failure", {"error": f"{type(exc).__name__}: {exc}"})
        raise
    finally:
        runner.cleanup()
    print(json.dumps({"status": "passed", "evidence": str(args.evidence)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
