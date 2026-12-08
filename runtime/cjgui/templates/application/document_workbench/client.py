#!/usr/bin/env python3
"""Typed document client example shipped with the document-workbench template.

This file is copied into every app created from this template and imports the
same-version typed client from the framework package the app was built against.
It does not open files or mutate anything by itself: it talks only to the
running app's public descriptor, so the app keeps path admission, save
ownership and document lifecycle decisions.

Usage (Python 3.11+, standard library only; run with `python -X utf8`):

    python -X utf8 client.py target   --descriptor <path> --resource 7201
    python -X utf8 client.py read     --descriptor <path> --resource 7201 --all
    python -X utf8 client.py replace  --descriptor <path> --resource 7201 \
        --start 10 --end 19 --text "新的文本"
    python -X utf8 client.py cas-demo --descriptor <path> --resource 7201 \
        --text "（CAS 演示）"          # 合法替换一次，再用旧目标重放，得到过期拒绝
    python -X utf8 client.py close    --descriptor <path> --resource 7201 --decision save
    python -X utf8 client.py open     --descriptor <path>

The descriptor path is printed by the app as `CJGUI_APP_DESCRIPTOR <path>` and is
also written to the file named by `CJGUI_DESCRIPTOR_FILE` when that environment
variable is set before starting the app. `--descriptor` may be omitted when the
same environment variable points at that file. When the app was created from an
exported SDK, the client also verifies that SDK's source manifest pin.

Operation notes:
- `read`/`replace` use UTF-8 byte ranges, not UTF-16 offsets.
- `replace` sends the target's current `document_version`. `cas-demo` performs a
  legal replacement and then replays the previous (now outdated) target so the
  CAS refusal is visible without a second client process.
- Aggregate context versions are not document versions and are never sent here.
"""

import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

FRAMEWORK_RELATIVE = "__CJGUI_FRAMEWORK_RELATIVE_PATH__"
SDK_MANIFEST_SHA256 = "__CJGUI_SDK_MANIFEST_SHA256__"


def app_root() -> Path:
    return Path(__file__).resolve().parent


def framework_root(root: Path) -> Path:
    """The same framework package the application was built against."""
    return (root / FRAMEWORK_RELATIVE).resolve()


def verified_sdk_root(framework: Path) -> Path | None:
    """Best-effort same-version pin: an exported SDK keeps the manifest two
    levels above the framework package. A plain source checkout has none, so
    the client still runs against the framework it was created with."""
    sdk = framework.parent.parent
    manifest = sdk / "source-manifest.json"
    if not SDK_MANIFEST_SHA256 or not manifest.is_file():
        return None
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


def connect(args):
    framework = framework_root(app_root())
    verified_sdk_root(framework)
    sys.path.insert(0, str(framework / "shared_operation_core"))
    from client import SharedOperationClient
    from cjgui_document_client import DocumentClient
    transport = SharedOperationClient.from_descriptor(str(descriptor_path(args.descriptor)))
    return DocumentClient(transport, binding_contract="fixed_text_document_workspace")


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


def main(argv):
    parser = argparse.ArgumentParser(description="SDK typed document client example")
    parser.add_argument("--descriptor", default=None,
                        help="descriptor path or the CJGUI_DESCRIPTOR_FILE marker file")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("target")
    p.add_argument("--resource", type=int, required=True)
    p.set_defaults(func=cmd_target)

    p = sub.add_parser("read")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--all", action="store_true")
    p.add_argument("--start", type=int)
    p.add_argument("--end", type=int)
    p.add_argument("--output")
    p.set_defaults(func=cmd_read)

    p = sub.add_parser("replace")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--start", type=int, required=True)
    p.add_argument("--end", type=int, required=True)
    p.add_argument("--text", required=True)
    p.set_defaults(func=cmd_replace)

    p = sub.add_parser("cas-demo")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--text", default="（CAS 演示）")
    p.set_defaults(func=cmd_cas_demo)

    p = sub.add_parser("close")
    p.add_argument("--resource", type=int, required=True)
    p.add_argument("--decision", choices=["save", "discard", "cancel"], default=None)
    p.set_defaults(func=cmd_close)

    p = sub.add_parser("open")
    p.set_defaults(func=cmd_open)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except SystemExit:
        raise
    except Exception as exc:  # surface protocol refusals as JSON, not a traceback
        print(json.dumps({"error": type(exc).__name__, "reason": str(exc)}, ensure_ascii=False))
        raise SystemExit(2)
