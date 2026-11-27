#!/usr/bin/env python3
"""Targeted client for the Windows multi-window workspace template.

Copied into every app created from this template. It imports only the
same-version SDK clients recorded in `cjgui-app.json`, validates that pin, and
talks exclusively to the running app's public descriptor; paths, document
lifecycle and business rules stay inside the application.

Usage (Python 3.11+, standard library only; run with `python -X utf8`):

    python -X utf8 client.py --descriptor <path> windows
    python -X utf8 client.py --descriptor <path> window-context <window-token>
    python -X utf8 client.py --descriptor <path> targets
    python -X utf8 client.py --descriptor <path> target-capabilities <region-token>
    python -X utf8 client.py --descriptor <path> target-structure <region-token>
    python -X utf8 client.py --descriptor <path> target-fields <region-token>
    python -X utf8 client.py --descriptor <path> target-instances <region-token>
    python -X utf8 client.py --descriptor <path> target-snapshot <region-token>
    python -X utf8 client.py --descriptor <path> target-submit <region-token> \
        <expected-version> <payload-file>
    python -X utf8 client.py --descriptor <path> target <resource>          # document target
    python -X utf8 client.py --descriptor <path> read <resource> --all
    python -X utf8 client.py --descriptor <path> replace <resource> \
        --start 10 --end 19 --text "新的文本"
    python -X utf8 client.py --descriptor <path> open
    python -X utf8 client.py --descriptor <path> close <resource> --decision save

Targets are enumerated from the live application; a token that was retired by a
window close/reopen or by a region rebind is rejected as `unknown_target` and is
never replaced with the current focus or the first live window. Region structure
submission uses the structure version read in the same reply (`STRUCTURE_VERSION`).
Document ranges are UTF-8 byte offsets and carry the document version CAS.
"""


import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

SDK_RELATIVE = "__CJGUI_SDK_RELATIVE__"
SDK_MANIFEST_SHA256 = "__CJGUI_SDK_MANIFEST_SHA256__"


def app_root() -> Path:
    return Path(__file__).resolve().parent


def sdk_root(root: Path) -> Path:
    sdk = (root / SDK_RELATIVE).resolve()
    manifest = sdk / "source-manifest.json"
    if not manifest.is_file():
        raise SystemExit(f"SDK manifest is missing: {manifest}")
    digest = hashlib.sha256(manifest.read_bytes()).hexdigest()
    if digest.lower() != SDK_MANIFEST_SHA256.lower():
        raise SystemExit(
            "SDK manifest does not match the pin recorded at create_app time: "
            f"{digest} != {SDK_MANIFEST_SHA256}")
    return sdk


def descriptor_path(argument: str | None) -> Path:
    """Accept either the live descriptor or the CJGUI_DESCRIPTOR_FILE marker.

    The app writes a marker file containing the descriptor path; users may also
    pass the descriptor directly. A descriptor starts with a JSON object, while
    the marker is one plain path line, so the two are unambiguous.
    """
    value = argument or os.environ.get("CJGUI_DESCRIPTOR_FILE")
    if not value:
        raise SystemExit("pass --descriptor <path> or set CJGUI_DESCRIPTOR_FILE")
    path = Path(value).expanduser()
    if not path.is_file():
        raise SystemExit(f"descriptor is missing: {path}")
    raw = path.read_text(encoding="utf-8", errors="replace")
    lines = raw.strip().splitlines()
    if len(lines) == 1 and Path(lines[0].strip()).is_file():
        # One plain path line that resolves to an existing file: marker file.
        path = Path(lines[0].strip())
    if not path.is_file():
        raise SystemExit(f"descriptor is missing: {path}")
    return path


def sdk_core():
    sdk = sdk_root(app_root())
    sys.path.insert(0, str(sdk / "framework" / "shared_operation_core"))
    return sdk


def connect_transport(args):
    sdk_core()
    from client import SharedOperationClient
    return SharedOperationClient.from_descriptor(str(descriptor_path(args.descriptor)))


def connect(args):
    sdk_core()
    from cjgui_document_client import DocumentClient
    return DocumentClient(connect_transport(args),
                          binding_contract="fixed_text_document_workspace")


def connect_generated(args):
    sdk_core()
    from cjgui_generated_client import GeneratedUiSession
    return GeneratedUiSession.connect(str(descriptor_path(args.descriptor)))


def target_json(target):
    return {
        "resource": target.resource_id,
        "document_version": target.document_version,
        "byte_length": target.byte_length,
        "aggregate_version": target.aggregate_version,
        "selection": target.selection,
        "declared_actions": list(target.declared_actions),
        "authorized_actions": list(target.authorized_actions),
    }


def cmd_target(args):
    documents = connect(args)
    print(json.dumps(target_json(documents.target(args.resource)), ensure_ascii=False))
    return 0


def cmd_read(args):
    documents = connect(args)
    target = documents.target(args.resource)
    start = 0 if args.all or args.start is None else args.start
    end = target.byte_length if args.all or args.end is None else args.end
    result = documents.read(target, start, end)
    record = {
        "target": target_json(target),
        "range": {"start": start, "end": end, "available": result.available,
                  "conflict": result.conflict, "reason": result.reason,
                  "version": result.version},
    }
    if result.content is not None:
        record["content"] = result.content
        record["content_bytes"] = len(result.content.encode("utf-8"))
        if args.output:
            Path(args.output).write_text(json.dumps(record, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(record, ensure_ascii=False))
    return 0


def mutation_json(target, result, requested_range):
    return {
        "target": target_json(target),
        "requested_range": requested_range,
        "document_version": target.document_version,
        "outcome": result.outcome,
        "reason": result.reason,
        "version_before": result.version_before,
        "version_after": result.version_after,
        "version_domain": result.version_domain,
    }


def cmd_replace(args):
    documents = connect(args)
    target = documents.target(args.resource)
    result = documents.replace(target, args.start, args.end, args.text)
    print(json.dumps(mutation_json(target, result, [args.start, args.end]), ensure_ascii=False))
    return 0 if result.outcome == "applied" else 1


def cmd_cas_demo(args):
    documents = connect(args)
    old_target = documents.target(args.resource)
    end = old_target.byte_length
    fresh = documents.replace(old_target, end, end, args.text)
    stale = documents.replace(old_target, end, end, "（过期写入）")
    print(json.dumps({
        "legal": mutation_json(old_target, fresh, [end, end]),
        "stale": mutation_json(old_target, stale, [end, end]),
        "stale_kept_old_version": stale.outcome != "applied" and fresh.outcome == "applied",
    }, ensure_ascii=False))
    return 0 if fresh.outcome == "applied" and stale.outcome != "applied" else 1


def cmd_close(args):
    documents = connect(args)
    target = documents.target(args.resource)
    result = documents.close(target, decision=args.decision,
                             expected_version=target.document_version)
    print(json.dumps({
        "resource": args.resource,
        "decision": args.decision,
        "outcome": result.outcome,
        "reason": result.reason,
        "version_before": result.version_before,
        "version_after": result.version_after,
    }, ensure_ascii=False))
    return 0 if result.outcome == "applied" else 1


def cmd_open(args):
    documents = connect(args)
    result = documents.open_authorized()
    record = {"outcome": result.outcome, "reason": result.reason,
              "version_before": result.version_before, "version_after": result.version_after}
    if result.outcome == "applied":
        new_id = documents.document_opened_since(result.version_before)
        record["new_resource"] = new_id
        record["target"] = target_json(documents.target(new_id))
    print(json.dumps(record, ensure_ascii=False))
    return 0 if result.outcome == "applied" else 1


def cmd_windows(args):
    response = connect_transport(args).get_window_targets()
    print(json.dumps({"kind": response.kind, "raw": response.raw}, ensure_ascii=False))
    return 0 if response.kind != "ERROR" else 1


def cmd_window_context(args):
    response = connect_transport(args).get_window_context(args.token)
    print(json.dumps({"kind": response.kind, "raw": response.raw}, ensure_ascii=False))
    return 0 if response.kind != "ERROR" else 1


def cmd_targets(args):
    print(json.dumps({"targets_raw": connect_generated(args).ui_targets()}, ensure_ascii=False))
    return 0


def cmd_target_read(which):
    def handler(args):
        session = connect_generated(args)
        if which == "capabilities":
            raw = session.target_capabilities(args.token)
        elif which == "structure":
            raw = session.target_structure(args.token)
        elif which == "fields":
            raw = session.target_fields(args.token)
        elif which == "instances":
            raw = session.target_instances(args.token)
        elif which == "snapshot":
            raw = session.target_snapshot(args.token)
        else:
            raise SystemExit(f"unsupported read: {which}")
        print(json.dumps({"kind": which, "raw": raw}, ensure_ascii=False))
        return 0
    return handler


def cmd_target_submit(args):
    session = connect_generated(args)
    payload = Path(args.payload).read_text(encoding="utf-8")
    raw = session.target_submit_text(args.token, payload, args.expected_version)
    print(json.dumps({"expected_version": args.expected_version, "raw": raw}, ensure_ascii=False))
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--descriptor", default=None,
                        help="live descriptor path or CJGUI_DESCRIPTOR_FILE marker")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("windows")
    p = sub.add_parser("window-context")
    p.add_argument("token")
    sub.add_parser("targets")
    for name in ("target-capabilities", "target-structure", "target-fields",
                 "target-instances", "target-snapshot"):
        p = sub.add_parser(name)
        p.add_argument("token")
    p = sub.add_parser("target-submit")
    p.add_argument("token")
    p.add_argument("expected_version", type=int)
    p.add_argument("payload")

    p = sub.add_parser("target")
    p.add_argument("--resource", type=int, required=True)
    p = sub.add_parser("read")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--all", action="store_true")
    p.add_argument("--start", type=int)
    p.add_argument("--end", type=int)
    p.add_argument("--output")
    p = sub.add_parser("replace")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--start", type=int, required=True)
    p.add_argument("--end", type=int, required=True)
    p.add_argument("--text", required=True)
    p = sub.add_parser("cas-demo")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--text", default="（CAS 演示）")
    p = sub.add_parser("close")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--decision", choices=["save", "discard", "cancel"], default=None)
    sub.add_parser("open")

    args = parser.parse_args(argv)
    if args.command == "windows":
        return cmd_windows(args)
    if args.command == "window-context":
        return cmd_window_context(args)
    if args.command == "targets":
        return cmd_targets(args)
    if args.command == "target-capabilities":
        return cmd_target_read("capabilities")(args)
    if args.command == "target-structure":
        return cmd_target_read("structure")(args)
    if args.command == "target-fields":
        return cmd_target_read("fields")(args)
    if args.command == "target-instances":
        return cmd_target_read("instances")(args)
    if args.command == "target-snapshot":
        return cmd_target_read("snapshot")(args)
    if args.command == "target-submit":
        return cmd_target_submit(args)
    if args.command == "target":
        return cmd_target(args)
    if args.command == "read":
        return cmd_read(args)
    if args.command == "replace":
        return cmd_replace(args)
    if args.command == "cas-demo":
        return cmd_cas_demo(args)
    if args.command == "close":
        return cmd_close(args)
    if args.command == "open":
        return cmd_open(args)
    raise SystemExit(f"unsupported command: {args.command}")


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
