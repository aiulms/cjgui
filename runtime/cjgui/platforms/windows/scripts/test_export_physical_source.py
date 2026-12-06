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
SOURCE_COMMIT = "2258623f6c77b77717afd0ae678cf54b12bc87ff"
RENDERER_UNITS = (
    "cjgui_windows_renderer_api_scene_diagnostics.c",
    "cjgui_windows_renderer_api_services.c",
    "cjgui_windows_renderer_api_window_selection.c",
    "cjgui_windows_renderer_app.c",
    "cjgui_windows_renderer_geometry.c",
    "cjgui_windows_renderer_gfx.c",
    "cjgui_windows_renderer_installed_range.c",
    "cjgui_windows_renderer_kernel.c",
    "cjgui_windows_renderer_ownedtext_gate.c",
    "cjgui_windows_renderer_plain_engine.c",
    "cjgui_windows_renderer_pointer_input.c",
    "cjgui_windows_renderer_present.c",
    "cjgui_windows_renderer_probes_and_answers.c",
    "cjgui_windows_renderer_scene.c",
    "cjgui_windows_renderer_textraster.c",
)
SIBLING_SOURCES = (
    "cjgui_windows_wic.c",
    "cjgui_windows_platform_answers.c",
    "cjgui_windows_system_services.c",
)
NATIVE_HEADERS = (
    "native/src/cjgui_windows_renderer_internal.h",
    "native/src/cjgui_windows_wic.h",
    "native/include/cjgui_internal_renderer.h",
)


def sdk_native_paths(units=RENDERER_UNITS):
    return {
        *(f"native/src/{name}" for name in units),
        *(f"native/src/{name}" for name in SIBLING_SOURCES),
        *NATIVE_HEADERS,
    }


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def make_native_sdk(root, *, units=RENDERER_UNITS, extra=None, with_marker=True):
    """Build a self-contained mock split_v1 SDK package and return its pin and native bytes."""
    contents = {}
    for index, path in enumerate(sorted(sdk_native_paths(units))):
        contents[path] = f"/* synthetic split native file {index}: {path} */\n".encode()
    contents.update(extra or {})
    for path, data in contents.items():
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    version = {
        "format": 1,
        "package": "cjgui-windows-dev-preview",
        "package_version": "W2-2G-test",
        "profile": "windows-x64-dev-preview",
        "source_commit": SOURCE_COMMIT,
        "cangjie_sdk": "1.1.5",
    }
    if with_marker:
        version["windows_renderer_source"] = {
            "mode": "working_tree_overlay",
            "layout": "split_v1",
            "units": list(units),
        }
    write_json(root / "VERSION.json", version)
    rows = []
    for path in sorted({*contents, "VERSION.json"}):
        data = (root / path).read_bytes()
        rows.append({"path": path, "bytes": len(data),
                     "sha256": hashlib.sha256(data).hexdigest(), "origin": "generated"})
    rows.sort(key=lambda row: row["path"])
    manifest = {
        "format": 1,
        "profile": version["profile"],
        "package": version["package"],
        "package_version": version["package_version"],
        "source_commit": version["source_commit"],
        "cangjie_sdk": version["cangjie_sdk"],
        "skill_version": "9",
        "files": rows,
    }
    manifest["exported_content_sha256"] = hashlib.sha256(
        "\n".join(f'{row["path"]} {row["sha256"]}' for row in rows).encode()).hexdigest()
    manifest["source_content_sha256"] = hashlib.sha256(
        "\n".join(f'{row["origin"]} {row["sha256"]}' for row in rows).encode()).hexdigest()
    manifest_path = root / "source-manifest.json"
    write_json(manifest_path, manifest)
    pin = hashlib.sha256(manifest_path.read_bytes()).hexdigest()
    return pin, {path: data for path, data in contents.items() if path.startswith("native/")}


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

    def test_exports_verified_native_sdk_closure_byte_for_byte(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, native = make_native_sdk(sdk)
            output = root / "physical with spaces"
            result = self.export(output, "--sdk-version", "1.1.5",
                                 "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertEqual(result.returncode, 0, result.stderr)
            lock = json.loads((output / "source-manifest.json").read_bytes())
            self.assertEqual(lock["native_sdk_manifest_sha256"], pin)
            self.assertEqual(lock["native_sdk"]["layout"], "split_v1")
            self.assertEqual(lock["native_sdk"]["units"], sorted(RENDERER_UNITS))
            self.assertEqual(lock["native_sdk"]["version_sha256"],
                             hashlib.sha256((sdk / "VERSION.json").read_bytes()).hexdigest())
            rows = {row["path"]: row for row in lock["files"] if row["path"].startswith("native/")}
            self.assertEqual(set(rows), sdk_native_paths())
            self.assertEqual(sum(1 for path in rows if path.endswith(".c")), 18)
            self.assertEqual(sum(1 for path in rows if path.endswith(".h")), 3)
            self.assertNotIn("native/src/cjgui_windows_renderer.c", rows)
            for path, data in native.items():
                self.assertEqual((output / path).read_bytes(), data)
                self.assertEqual(rows[path]["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(rows[path]["origin_sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(rows[path]["origin"], f"sdk:{path}")
            observed = {p.relative_to(output).as_posix() for p in output.rglob("*") if p.is_file()}
            self.assertEqual(observed, {"source-manifest.json",
                                        *(row["path"] for row in lock["files"])})

    def test_repeats_native_sdk_export_without_rewriting(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(sdk)
            output = root / "physical"
            arguments = ("--sdk-version", "1.1.5", "--windows-native-sdk", sdk,
                         "--expected-native-sdk-manifest-sha256", pin)
            first = self.export(output, *arguments)
            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertTrue(json.loads(first.stdout)["written"])
            manifest = output / "source-manifest.json"
            previous_mtime = manifest.stat().st_mtime_ns
            second = self.export(output, *arguments)
            self.assertEqual(second.returncode, 0, second.stderr)
            self.assertFalse(json.loads(second.stdout)["written"])
            self.assertEqual(manifest.stat().st_mtime_ns, previous_mtime)

    def test_rejects_windows_renderer_and_native_sdk_together(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(sdk)
            output = root / "invalid"
            result = self.export(output, "--windows-renderer", root / "renderer.c",
                                 "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("not allowed with", result.stderr)
            self.assertFalse(output.exists())

    def test_rejects_wrong_native_sdk_manifest_pin(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            make_native_sdk(sdk)
            output = root / "invalid"
            result = self.export(output, "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", "0" * 64)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("does not match the expected pin", result.stderr)
            self.assertFalse(output.exists())

    def test_rejects_native_sdk_without_split_version_marker(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(sdk, with_marker=False)
            output = root / "invalid"
            result = self.export(output, "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("windows_renderer_source", result.stderr)
            self.assertFalse(output.exists())

    def test_rejects_missing_native_sdk_unit(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(sdk)
            (sdk / "native/src" / RENDERER_UNITS[0]).unlink()
            output = root / "invalid"
            result = self.export(output, "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("native tree mismatch", result.stderr)
            self.assertFalse(output.exists())

    def test_rejects_tampered_native_sdk_bytes(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(sdk)
            target = sdk / "native/src" / SIBLING_SOURCES[0]
            data = bytearray(target.read_bytes())
            data[0] ^= 0xff
            target.write_bytes(bytes(data))
            output = root / "invalid"
            result = self.export(output, "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("bytes differ from the manifest", result.stderr)
            self.assertFalse(output.exists())

    def test_rejects_legacy_monolith_in_native_sdk(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sdk = root / "sdk"
            pin, _ = make_native_sdk(
                sdk, extra={"native/src/cjgui_windows_renderer.c": b"/* legacy monolith */\n"})
            output = root / "invalid"
            result = self.export(output, "--windows-native-sdk", sdk,
                                 "--expected-native-sdk-manifest-sha256", pin)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("legacy renderer monolith", result.stderr)
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
