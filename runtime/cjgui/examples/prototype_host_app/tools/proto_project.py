#!/usr/bin/env python3
"""Public project-bundle tool for the OHOS prototype workspace host.

The app exposes two ordinary shared-operation actions on the documented
generated-UI connection:

  WORKSPACE_EXPORT_PROJECT  -> REASON project_exported:<hex bundle JSON>
  WORKSPACE_IMPORT_PROJECT  -> arguments bundle (STRING), name (STRING)

Both use the existing project directory format and PrototypeWorkspaceLoader;
import writes only a new project directory and the active-project pointer, then
the same HAP must be restarted (the app reports `restart_required`).

Usage (forward once per device session):
  hdc fport tcp:17856 tcp:7856
  python3 proto_project.py export workspace.bundle.json
  python3 proto_project.py inspect workspace.bundle.json
  python3 proto_project.py import workspace.bundle.json ExternalNotes
"""
import json
import sys

import os
HERE = os.path.dirname(os.path.abspath(__file__))
SDK_CLIENT = os.environ.get("CJGUI_SDK_CLIENT") or os.path.abspath(
    os.path.join(HERE, "..", "..", "..", "shared_operation_core"))
DEVICE_PORT = int(os.environ.get("CJGUI_OHOS_DEVICE_PORT", "7856"))
sys.path.insert(0, SDK_CLIENT)

from cjgui_generated_client import (  # noqa: E402
    GeneratedUiSession,
    SharedOperationArgument,
)

CAPABILITY = "prototype-workspace-ohos-capability"
CALLER = "prototype-workspace-ohos-model"


def connect(capability: str = CAPABILITY):
    return GeneratedUiSession.connect_forwarded_tcp(
        target="127.0.0.1:5555",
        local_port=17856,
        device_port=DEVICE_PORT,
        capability=capability,
        caller=CALLER,
    )


def export_bundle(path: str) -> None:
    session = connect()
    response = session.invoke_action("WORKSPACE_EXPORT_PROJECT", [])
    reason = response.value("REASON")[0]
    prefix = "project_exported:"
    if not reason.startswith(prefix):
        raise SystemExit(f"export refused: {reason}")
    bundle_text = bytes.fromhex(reason[len(prefix):]).decode("utf-8")
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(bundle_text)
    print(f"exported {path} bytes={len(bundle_text)}")


def inspect_bundle(path: str) -> None:
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    print("format:", data.get("format"), "version:", data.get("format_version"))
    print("name:", data.get("name"), "files:", len(data.get("files", [])))
    for item in data.get("files", []):
        print(f"  {item.get('path')} {item.get('encoding')} {len(item.get('data', ''))}")


def import_bundle(path: str, name: str) -> None:
    with open(path, encoding="utf-8") as handle:
        bundle_text = handle.read()
    session = connect()
    response = session.invoke_action(
        "WORKSPACE_IMPORT_PROJECT",
        [],
        [
            SharedOperationArgument.string("bundle", bundle_text),
            SharedOperationArgument.string("name", name),
        ],
    )
    print(response.raw)


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else "inspect"
    if command == "export" and len(sys.argv) == 3:
        export_bundle(sys.argv[2])
    elif command == "inspect" and len(sys.argv) == 3:
        inspect_bundle(sys.argv[2])
    elif command == "import" and len(sys.argv) == 4:
        import_bundle(sys.argv[2], sys.argv[3])
    else:
        raise SystemExit(__doc__)