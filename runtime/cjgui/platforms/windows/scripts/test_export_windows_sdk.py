#!/usr/bin/env python3
"""Checks for the Windows SDK exporter's starter resource closure.

Run: python3 -B platforms/windows/scripts/test_export_windows_sdk.py
"""

import hashlib
import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import export_windows_sdk as exporter  # noqa: E402

REPO = HERE.parents[4]
TEMPLATES = REPO / "runtime/cjgui/templates/windows_application"


def template_files(name, entries):
    """Same shape as the exporter's `files`: path -> (bytes, origin)."""
    return {f"templates/{name}/{path}": ((data if isinstance(data, bytes) else data.encode()), "test")
            for path, data in entries.items()}


def manifest(working):
    return json.dumps({"workingDirectory": working})


class TemplateResourceClosureTest(unittest.TestCase):
    def test_complete_template_passes(self):
        files = template_files("starter", {
            "cjgui-app.json.template": manifest("resources"),
            "src/main.cj": 'a("composable-beacon.png", "b.jpg")\n',
            "resources/composable-beacon.png": b"png", "resources/b.jpg": b"jpg"})
        exporter.verify_template_resource_closure(files)

    def test_referenced_image_must_ship_inside_the_working_directory(self):
        files = template_files("starter", {
            "cjgui-app.json.template": manifest("resources"),
            "src/main.cj": 'a("workspace-beacon.png")\n',
            "resources/other.png": b"png"})
        with self.assertRaisesRegex(ValueError, r"starter references 'workspace-beacon\.png' but ships no resources/workspace-beacon\.png"):
            exporter.verify_template_resource_closure(files)

    def test_declared_working_directory_must_ship(self):
        files = template_files("starter", {
            "cjgui-app.json.template": manifest("resources"),
            "src/main.cj": "a()\n"})
        with self.assertRaisesRegex(ValueError, "declares workingDirectory='resources' but ships no such folder"):
            exporter.verify_template_resource_closure(files)

    def test_app_working_directory_has_no_resources_root(self):
        exporter.verify_template_resource_closure(template_files("starter", {
            "cjgui-app.json.template": manifest("app"), "src/main.cj": "a()\n"}))

    def test_image_beside_the_sources_does_not_count(self):
        files = template_files("starter", {
            "cjgui-app.json.template": manifest("resources"),
            "src/main.cj": 'a("composable-beacon.png")\n',
            "resources/other.png": b"png",
            "composable-beacon.png": b"png"})
        with self.assertRaisesRegex(ValueError, "ships no resources/composable-beacon.png"):
            exporter.verify_template_resource_closure(files)

    def test_test_sources_and_non_image_literals_are_ignored(self):
        exporter.verify_template_resource_closure(template_files("starter", {
            "cjgui-app.json.template": manifest("resources"),
            "src/main.cj": 'a(".png", "not an image.png" + x)\n',
            "resources/other.png": b"png",
            "src/probe_test.cj": 'a("missing.png")\n'}))

    def test_templates_without_a_manifest_are_not_starters(self):
        exporter.verify_template_resource_closure(template_files("notes", {"README.md": "x"}))

    def test_shipped_templates_close_their_resources(self):
        files = {}
        for path in sorted(TEMPLATES.rglob("*")):
            if path.is_file() and not set(path.relative_to(TEMPLATES).parts) & exporter.SKIP_DIR_NAMES:
                files[f"templates/{path.relative_to(TEMPLATES).as_posix()}"] = (path.read_bytes(), path)
        exporter.verify_template_resource_closure(files)

    def test_workspace_beacon_is_the_framework_beacon(self):
        shipped = (TEMPLATES / "workspace_workbench/resources/workspace-beacon.png").read_bytes()
        framework = (REPO / "runtime/cjgui/resources/composable-beacon.png").read_bytes()
        self.assertEqual(hashlib.sha256(shipped).hexdigest(),
                         "9844e79644ffd9e8c77f4fdae1ed3a142f2223bef757fb46970ecf3e809f3b21")
        self.assertEqual(shipped, framework)

    def test_workspace_config_relative_documents_exist(self):
        root = TEMPLATES / "workspace_workbench"
        names = [line.split("|")[1] for line in (root / "workspace.cfg").read_text().splitlines()
                 if line.strip() and not line.startswith("#")]
        self.assertEqual(names, ["docs/a.txt", "docs/b.txt"])
        for name in names:
            self.assertTrue((root / name).is_file(), name)


if __name__ == "__main__":
    unittest.main()
