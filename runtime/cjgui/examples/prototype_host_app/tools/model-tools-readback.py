#!/usr/bin/env python3
"""Prototype-host field readback through the PUBLIC typed generated client.

Model/consumer side of the loop: discover, then read the owner projection
(draft/applied/version/availability/validation) — never a private hook into
the application. Same source as the tools delivered next to this file.

Usage:
    python3 readback.py DESCRIPTOR [--json]

Requires Python 3.10+ (same as cjgui_generated_edit.py).
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from cjgui_generated_client import GeneratedUiSession  # noqa: E402


def main(argv):
    if len(argv) < 2:
        print("usage: readback.py DESCRIPTOR [--json]", file=sys.stderr)
        return 2
    descriptor = argv[1]
    as_json = "--json" in argv[2:]
    session = GeneratedUiSession.connect(descriptor)
    if True:
        capabilities = session.capabilities()
        fields = session.fields()
        snapshot = session.snapshot()
        rows = []
        for field in fields:
            rows.append({
                "field": field.field_id,
                "owner": getattr(field, "owner_resource_id", None),
                "draft": field.draft,
                "applied": field.applied,
                "draft_version": field.draft_version,
                "field_version": field.field_version,
                "available": field.available,
                "reason": field.blocked_reason,
                "validation": field.validation_error,
                "validation_state": field.validation_state,
            })
        payload = {
            "surface_protocol": getattr(capabilities.surface, "protocol", ""),
            "surface_stability": getattr(capabilities.surface, "stability", ""),
            "structure_version": snapshot.accepted_structure_version,
            "scene_state": snapshot.candidate_state,
            "window_accepted_scene_version": snapshot.window_accepted_scene_version,
            "owner_field_revision": snapshot.owner_field_revision,
            "fields": rows,
        }
        if as_json:
            print(json.dumps(payload, ensure_ascii=False, indent=2, default=str))
        else:
            print(f"STRUCTURE {snapshot.accepted_structure_version} SCENE {snapshot.candidate_state} "
                  f"WINDOW_SCENE {snapshot.window_accepted_scene_version} "
                  f"OWNER_FIELD_REV {snapshot.owner_field_revision}")
            for row in rows:
                print(
                    f"FIELD {row['field']} draft={row['draft']!r} applied={row['applied']!r} "
                    f"fieldVersion={row['field_version']} available={row['available']} "
                    f"validation={row['validation']!r} reason={row['reason']!r}")
        return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
