import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest


HERE = Path(__file__).resolve().parent
EXPORT = HERE / "export_physical_source.py"


class ExportPhysicalSourceTest(unittest.TestCase):
    def export(self, output, *args):
        return subprocess.run(
            [sys.executable, str(EXPORT), "--output", str(output), *map(str, args)],
            capture_output=True, text=True, check=False,
        )

    def test_exports_only_locked_windows_inputs_and_reuses_identical_snapshot(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "input with spaces"
            result = self.export(output)
            self.assertEqual(result.returncode, 0, result.stderr)
            manifest = output / "source-manifest.json"
            lock = json.loads(manifest.read_bytes())
            observed = {p.relative_to(output).as_posix() for p in output.rglob("*") if p.is_file()}
            self.assertEqual(observed, {"source-manifest.json", *(row["path"] for row in lock["files"])})
            self.assertEqual(lock["source_commit"], "2258623f6c77b77717afd0ae678cf54b12bc87ff")
            self.assertEqual(lock["source_mode"], "git_revision")
            self.assertEqual(lock["source_sdk"], "1.1.3")
            self.assertEqual(lock["sdk"], "1.1.3")
            for row in lock["files"]:
                data = (output / row["path"]).read_bytes()
                self.assertEqual(hashlib.sha256(data).hexdigest(), row["sha256"])
                self.assertEqual(len(data), row["bytes"])
            self.assertIn("native/src/cjgui_windows_renderer.c", observed)
            self.assertIn("framework/src/windows_application_host.cj", observed)
            self.assertNotIn("framework/src/runtime_state.cj", observed)
            self.assertFalse(any("/target/" in p or p.endswith("_test.cj") for p in observed))
            app = tomllib.loads((output / "app/cjpm.toml").read_text())
            self.assertEqual(app["package"]["cjc-version"], "1.1.3")
            self.assertIn("-ldwrite", app["package"]["link-option"])
            self.assertNotIn("-framework", app["package"]["link-option"])
            app_source = (output / "app/src/main.cj").read_text()
            self.assertIn("cjgui_windows_mixed_form_app", app_source)
            self.assertIn("cjguiComposableScrollArea(101", app_source)
            self.assertIn("已应用 v${draft.appliedConfigVersion}", app_source)
            self.assertIn("上下两区编辑同一份通知草稿。", app_source)
            self.assertIn("statusContextVersion == draft.contextVersion", app_source)
            self.assertIn("draft.statusMessage", app_source)
            self.assertEqual(app_source.count("statusContextVersion = domain.draftSnapshot().contextVersion"), 2)
            previous_mtime = manifest.stat().st_mtime_ns
            self.assertEqual(self.export(output).returncode, 0)
            self.assertEqual(manifest.stat().st_mtime_ns, previous_mtime)

    def test_refuses_to_overwrite_a_changed_snapshot(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "source"
            result = self.export(output)
            self.assertEqual(result.returncode, 0, result.stderr)
            edited = output / "app/src/main.cj"
            edited.write_text("keep this file")
            result = self.export(output)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("changed", result.stderr)
            self.assertEqual(edited.read_text(), "keep this file")

    def test_replaces_intact_snapshot_with_an_explicit_client_overlay(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "source"
            self.assertEqual(self.export(output).returncode, 0)
            client = Path(temp) / "client.py"
            client.write_text("# Windows client overlay\n")
            self.assertNotEqual(self.export(output, "--windows-client", client).returncode, 0)
            result = self.export(output, "--windows-client", client, "--replace")
            self.assertEqual(result.returncode, 0, result.stderr)
            lock = json.loads((output / "source-manifest.json").read_bytes())
            row = next(row for row in lock["files"] if row["path"] == "framework/shared_operation_core/client.py")
            self.assertEqual(row["origin"], str(client.resolve()))
            self.assertEqual((output / row["path"]).read_bytes(), client.read_bytes())
            self.assertEqual(row["sha256"], hashlib.sha256(client.read_bytes()).hexdigest())

    def test_windows_115_updates_all_four_package_manifests_and_retains_source_identity(self):
        with tempfile.TemporaryDirectory() as temp:
            baseline = Path(temp) / "windows-1.1.3"
            upgraded = Path(temp) / "windows-1.1.5"
            self.assertEqual(self.export(baseline).returncode, 0)
            result = self.export(upgraded, "--sdk-version", "1.1.5")
            self.assertEqual(result.returncode, 0, result.stderr)
            baseline_lock = json.loads((baseline / "source-manifest.json").read_bytes())
            upgraded_lock = json.loads((upgraded / "source-manifest.json").read_bytes())
            self.assertEqual(upgraded_lock["source_commit"], baseline_lock["source_commit"])
            self.assertEqual(upgraded_lock["source_sdk"], "1.1.3")
            self.assertEqual(upgraded_lock["sdk"], "1.1.5")
            paths = {p.relative_to(upgraded).as_posix() for p in upgraded.rglob("cjpm.toml")}
            self.assertEqual(paths, {
                "app/cjpm.toml",
                "framework/cjpm.toml",
                "framework/shared_operation_core/cjpm.toml",
                "framework/examples/notification_threshold_application/cjpm.toml",
            })
            for path in paths:
                original = tomllib.loads((baseline / path).read_text())
                changed = tomllib.loads((upgraded / path).read_text())
                self.assertEqual(original["package"]["cjc-version"], "1.1.3")
                original["package"]["cjc-version"] = "1.1.5"
                self.assertEqual(changed, original)
            original_files = {row["path"]: row for row in baseline_lock["files"]}
            changed_paths = set()
            for row in upgraded_lock["files"]:
                original = original_files[row["path"]]
                self.assertEqual(row["origin_sha256"], original["origin_sha256"])
                if row["sha256"] != original["sha256"]:
                    changed_paths.add(row["path"])
            self.assertEqual(changed_paths, paths)

    def test_rejects_unsupported_windows_sdk_before_creating_output(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "invalid"
            result = self.export(output, "--sdk-version", "1.1.4")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("invalid choice", result.stderr)
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
