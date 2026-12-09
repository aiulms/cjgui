#!/usr/bin/env python3
"""Checks for the Windows SDK exporter.

Run: python3 -B runtime/cjgui/platforms/windows/scripts/test_export_windows_sdk.py
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path, PurePosixPath
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import export_windows_sdk as exporter  # noqa: E402

REPO = HERE.parents[4]
TEMPLATES = REPO / "runtime/cjgui/templates/windows_application"
FRAMEWORK_SRC = REPO / exporter.FRAMEWORK / "src"
SHARED_SRC = REPO / exporter.SHARED / "src"
RULE_SET_SRC = REPO / exporter.RULE_SET / "src"

WIC_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_wic.c"
WIC_HEADER_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_wic.h"
ANSWERS_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_platform_answers.c"
SYSTEM_SERVICES_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_system_services.c"
PUBLIC_HEADER_ORIGIN = f"{exporter.FRAMEWORK}/native/cjgui_internal_renderer.h"

NATIVE_CLOSURE_ORIGINS = (
    *(f"{exporter.NATIVE}/{name}" for name in exporter.RENDERER_UNITS),
    f"{exporter.NATIVE}/{exporter.RENDERER_PRIVATE_HEADER}",
    *(f"{exporter.NATIVE}/{name}" for name in exporter.NATIVE_SIBLING_FILES),
    PUBLIC_HEADER_ORIGIN,
)


def live_bytes(origin):
    return (REPO / origin).read_bytes()


def git_head():
    return exporter.git("rev-parse", "--verify", "HEAD^{commit}").decode().strip()


class FakeSource:
    """Minimal Source stand-in that keeps pinned and live reads separate."""

    def __init__(self, pinned_files, live_files, frozen=True):
        self.pinned_files = pinned_files
        self.live_files = live_files
        self.frozen = object() if frozen else None
        self.reads = {}
        self.live_reads = {}

    def read(self, origin):
        data = (self.pinned_files if self.frozen is not None else self.live_files)[origin]
        self.reads[origin] = hashlib.sha256(data).hexdigest()
        return data

    def read_live(self, origin):
        data = self.live_files[origin]
        self.live_reads[origin] = hashlib.sha256(data).hexdigest()
        return data


class SourceSelectionTest(unittest.TestCase):
    def test_default_revision_is_head_not_a_historical_pin(self):
        self.assertEqual(exporter.DEFAULT_SOURCE_REVISION, "HEAD")
        self.assertEqual(exporter.Source("HEAD").commit, git_head())
        self.assertNotIn("2258623f", Path(exporter.__file__).read_text(encoding="utf-8"))

    def test_full_sha_revision_is_supported(self):
        head = git_head()
        source = exporter.Source(head)
        self.assertEqual(source.commit, head)
        self.assertEqual(source.mode, "git_revision")
        self.assertIsNotNone(source.frozen)

    def test_source_tree_reads_the_working_tree(self):
        source = exporter.Source(None)
        self.assertIsNone(source.frozen)
        self.assertEqual(source.mode, "working_tree")
        self.assertEqual(source.commit, git_head())

    def test_revision_archive_carries_same_source_packages(self):
        revision = exporter.Source("HEAD")
        tree = exporter.Source(None)
        for root in (exporter.FRAMEWORK, exporter.SHARED, exporter.RULE_SET):
            files = revision.package_files(root)
            self.assertTrue(files, root)
            self.assertTrue(all(path.startswith(f"{root}/src/") for path in files), root)
            self.assertEqual(files, tree.package_files(root), root)
        self.assertIn(f"{exporter.RULE_SET}/cjpm.toml", revision.frozen)
        self.assertIn(f"{exporter.SHARED}/client.py", revision.frozen)
        self.assertIn(f"{exporter.SHARED}/DOCUMENT_CLIENT.md", revision.frozen)
        self.assertIn(b'"../../shared_operation_core"',
                      revision.frozen[f"{exporter.RULE_SET}/cjpm.toml"])

    def test_package_files_is_recursive_and_excludes_tests(self):
        files = exporter.Source(None).package_files(exporter.FRAMEWORK)
        expected = sorted(
            path.relative_to(REPO).as_posix()
            for path in FRAMEWORK_SRC.rglob("*.cj")
            if not path.name.endswith("_test.cj"))
        self.assertEqual(files, expected)
        self.assertTrue(any(path.startswith(f"{exporter.FRAMEWORK}/src/demo_support/")
                            for path in files))
        self.assertFalse(any(path.endswith("_test.cj") for path in files))

    def test_no_mixed_source_snapshot_api_remains(self):
        script = Path(exporter.__file__).read_text(encoding="utf-8")
        for retired in ("APPROVED_SHARED_SOURCE", "SharedSnapshot", "--shared-source",
                        "sdk-common-r17-plus-windows-p36"):
            self.assertNotIn(retired, script)


class SameSourceCollectTest(unittest.TestCase):
    """One working-tree export exercises every same-revision input."""

    @classmethod
    def setUpClass(cls):
        cls.files, cls.version = exporter.collect("1.1.5", "w32-test", None)

    def framework_exported(self):
        return {path.removeprefix("framework/src/") for path in self.files
                if path.startswith("framework/src/")}

    def shared_exported(self):
        return {path.removeprefix("framework/shared_operation_core/") for path in self.files
                if path.startswith("framework/shared_operation_core/")}

    def rule_set_exported(self):
        return {path.removeprefix("framework/rule_set_application/") for path in self.files
                if path.startswith("framework/rule_set_application/")}

    def test_framework_sources_are_the_recursive_production_set(self):
        expected = {path.relative_to(FRAMEWORK_SRC).as_posix()
                    for path in FRAMEWORK_SRC.rglob("*.cj")
                    if not path.name.endswith("_test.cj")}
        exported = {exporter.export_cj_relative(f"{exporter.FRAMEWORK}/src/{rel}", rel)
                    for rel in expected}
        self.assertEqual(self.framework_exported(), exported)
        self.assertGreater(len(expected), 600)
        self.assertTrue(any(name.startswith("demo_support/") for name in expected))
        self.assertFalse(any(name.endswith("_test.cj") for name in self.framework_exported()))
        self.assertEqual(
            {origin for path, (_, origin) in self.files.items()
             if path.startswith("framework/src/")},
            {f"{exporter.FRAMEWORK}/src/{rel}" for rel in expected})
        for path in self.files:
            name = PurePosixPath(path).name
            self.assertLessEqual(len(name), exporter.MAX_EXPORT_FILENAME, path)
            if path.endswith(".cj"):
                self.assertLessEqual(len(name), exporter.MAX_EXPORT_CJ_FILENAME, path)
        self.assertEqual(self.version["framework_filename_max_chars"],
                         exporter.MAX_EXPORT_CJ_FILENAME)
        self.assertGreaterEqual(self.version["framework_shortened_source_count"], 29)

    def test_framework_sources_list_matches_exported_files(self):
        listed = self.files["framework/framework-sources.txt"][0].decode().splitlines()
        self.assertEqual(listed, sorted(self.framework_exported()))
        self.assertEqual(len(listed), len(set(listed)))

    def test_framework_manifest_is_sdk_125_windows_static(self):
        manifest = tomllib.loads(self.files["framework/cjpm.toml"][0].decode())
        self.assertEqual(manifest["package"]["cjc-version"], "1.1.5")
        self.assertEqual(manifest["package"]["output-type"], "static")
        self.assertEqual(manifest["dependencies"],
                         {"cjgui_shared_operation_core": {"path": "./shared_operation_core"}})
        self.assertEqual(manifest["ffi"]["c"]["cjgui_internal_renderer"]["path"], "./native/lib")
        self.assertIn("cjgui_ohos_slider_capture=off",
                      manifest["package"]["compile-option"])

    def test_shared_operation_core_is_complete_from_one_source(self):
        expected = {path.relative_to(SHARED_SRC).as_posix()
                    for path in SHARED_SRC.rglob("*.cj")
                    if not path.name.endswith("_test.cj")}
        exported = {path.removeprefix("src/") for path in self.shared_exported()
                    if path.startswith("src/")}
        self.assertEqual(exported, expected)
        for name in exporter.SHARED_PUBLIC_FILES:
            path = f"framework/shared_operation_core/{name}"
            self.assertIn(path, self.files)
            self.assertEqual(self.files[path][0], live_bytes(f"{exporter.SHARED}/{name}"), name)
        manifest = tomllib.loads(
            self.files["framework/shared_operation_core/cjpm.toml"][0].decode())
        self.assertEqual(manifest["package"]["cjc-version"], "1.1.5")
        self.assertEqual(manifest["package"]["name"], "cjgui_shared_operation_core")

    def test_shared_client_keeps_windows_private_dacl_verification(self):
        client = self.files["framework/shared_operation_core/client.py"][0]
        self.assertEqual(client, live_bytes(f"{exporter.SHARED}/client.py"))
        self.assertIn(b"_require_private_windows_handle", client)
        self.assertIn(b"DACL_SECURITY_INFORMATION", client)

    def test_rule_set_application_resolves_from_the_exported_layout(self):
        expected = {path.relative_to(RULE_SET_SRC).as_posix()
                    for path in RULE_SET_SRC.rglob("*.cj")
                    if not path.name.endswith("_test.cj")}
        exported = {path.removeprefix("src/") for path in self.rule_set_exported()
                    if path.startswith("src/")}
        self.assertEqual(exported, expected)
        self.assertFalse(any(name.endswith("_test.cj") for name in self.rule_set_exported()))
        manifest = tomllib.loads(
            self.files["framework/rule_set_application/cjpm.toml"][0].decode())
        self.assertEqual(manifest["package"]["cjc-version"], "1.1.5")
        self.assertEqual(manifest["dependencies"]["cjgui_shared_operation_core"],
                         {"path": "../shared_operation_core"})
        self.assertTrue(any(path.startswith("framework/shared_operation_core/")
                            for path in self.files))

    def test_native_closure_is_the_22_file_split_v1(self):
        native = {path for path in self.files if path.startswith("native/")}
        self.assertEqual(sum(1 for path in native if path.endswith(".c")), 19)
        self.assertEqual(sum(1 for path in native if path.endswith(".h")), 3)
        self.assertEqual(len(native), 22)
        self.assertNotIn("native/src/cjgui_windows_renderer.c", native)
        self.assertIn("native/src/cjgui_windows_renderer_internal.h", native)
        self.assertIn("native/include/cjgui_internal_renderer.h", native)
        for name in (*exporter.RENDERER_UNITS, *exporter.NATIVE_SIBLING_FILES):
            self.assertIn(f"native/src/{name}", native)
        self.assertNotIn("native/src/cjgui_windows_posix_compat.c", native)
        self.assertNotIn("native/src/pharos_windows_app_support.c", native)
        self.assertNotIn("native/src/pharos_windows_abi.h", native)
        self.assertFalse(any("pharos_" in path for path in native))

    def test_exported_wic_keeps_the_jpeg_dimension_detector(self):
        wic = self.files["native/src/cjgui_windows_wic.c"][0]
        self.assertIn(b"has_jpeg_sof", wic)
        self.assertIn(b"detect_image_dimensions", wic)
        self.assertEqual(wic, live_bytes(WIC_ORIGIN))

    def test_exported_wic_compiles_with_mingw(self):
        compiler = shutil.which("x86_64-w64-mingw32-gcc")
        if compiler is None:
            self.skipTest("MinGW x64 compiler is not installed")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "cjgui_windows_wic.c").write_bytes(
                self.files["native/src/cjgui_windows_wic.c"][0])
            (root / "cjgui_windows_wic.h").write_bytes(
                self.files["native/src/cjgui_windows_wic.h"][0])
            result = subprocess.run(
                [compiler, "-std=c11", "-O2", "-D_WIN32_WINNT=0x0A00",
                 "-I", str(root), "-c", str(root / "cjgui_windows_wic.c"),
                 "-o", str(root / "wic.o")],
                capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertGreater((root / "wic.o").stat().st_size, 0)

    def test_version_records_the_same_revision_identity(self):
        self.assertEqual(self.version["source_commit"], git_head())
        self.assertEqual(self.version["source_mode"], "working_tree")
        self.assertEqual(self.version["cangjie_sdk"], "1.1.5")
        self.assertEqual(self.version["framework_source_count"],
                         len(self.framework_exported()))
        renderer = self.version["windows_renderer_source"]
        self.assertEqual(renderer["layout"], "split_v1")
        self.assertEqual(renderer["units"], sorted(exporter.RENDERER_UNITS))
        self.assertEqual(len(renderer["units"]), 16)
        for retired in ("shared_source", "shared_source_selected_files",
                        "native_backports_sha256", "shared_core_backports_sha256",
                        "shared_core_backports", "common_overlay_sha256",
                        "shared_client_overlays"):
            self.assertNotIn(retired, self.version)

    def test_no_retired_mixed_source_reference_survives(self):
        texts = [self.files[exporter.VERSION][0].decode(),
                 self.files["framework/framework-sources.txt"][0].decode(),
                 self.files["framework/cjpm.toml"][0].decode(),
                 self.files["framework/shared_operation_core/cjpm.toml"][0].decode(),
                 self.files["framework/rule_set_application/cjpm.toml"][0].decode()]
        for text in texts:
            for marker in ("sdk-common-r17-plus-windows-p36", "2258623f",
                           "APPROVED_SHARED_SOURCE", "--shared-source",
                           "working_tree_overlay", "approved r17 common source",
                           "common overlay"):
                self.assertNotIn(marker, text)

    def test_origin_records_stay_same_source(self):
        for path, (_, origin) in self.files.items():
            if path in (exporter.VERSION,) or path in (
                    "framework/cjpm.toml", "framework/framework-sources.txt"):
                continue
            self.assertNotIn("approved", origin, path)
            self.assertNotIn("overlay", origin, path)
            self.assertNotIn("r17", origin, path)
        self.assertEqual(self.files[exporter.VERSION][1], "generated")

    def test_two_exports_are_byte_identical(self):
        again, version = exporter.collect("1.1.5", "w32-test", None)
        self.assertEqual(again, self.files)
        self.assertEqual(version, self.version)

    def test_write_export_matches_manifest_and_version_identity(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "sdk"
            result = exporter.write_export(self.files, self.version, output, False)
            lock = exporter.verify_export(output)
            self.assertEqual(result["files"], len(self.files))
            for field in ("profile", "package", "package_version", "source_commit",
                          "cangjie_sdk", "skill_version"):
                self.assertEqual(lock[field], self.version[field], field)
            self.assertEqual({row["path"] for row in lock["files"]}, set(self.files))
            on_disk = {path.relative_to(output).as_posix()
                       for path in output.rglob("*") if path.is_file()}
            self.assertEqual(on_disk, set(self.files) | {exporter.MANIFEST})
            self.assertEqual(json.loads((output / exporter.VERSION).read_bytes()),
                             self.version)


class ExportFilenameNormalizationTest(unittest.TestCase):
    """Cangjie 1.1.5 on Windows rejects a `.cj` file name over 206 characters."""

    def test_names_at_or_below_the_limit_are_unchanged(self):
        for relative in ("windows_application_host.cj", "demo_support/beacon.cj",
                         "a" * 137 + ".cj"):
            origin = f"{exporter.FRAMEWORK}/src/{relative}"
            self.assertEqual(exporter.export_cj_relative(origin, relative), relative)

    def test_long_names_are_deterministically_shortened(self):
        for length in (141, 249):
            relative = f"demo_support/{'s' * (length - 3)}.cj"
            origin = f"{exporter.FRAMEWORK}/src/{relative}"
            short = exporter.export_cj_relative(origin, relative)
            self.assertTrue(short.startswith("demo_support/"), short)
            name = PurePosixPath(short).name
            self.assertEqual(len(name), exporter.MAX_EXPORT_CJ_FILENAME)
            self.assertRegex(name, r"__[0-9a-f]{12}\.cj$")
            self.assertEqual(short, exporter.export_cj_relative(origin, relative))

    def test_same_prefix_long_names_do_not_collide(self):
        prefix = "p" * 130
        first, second = (f"{prefix}{tail * 107}.cj" for tail in ("a", "b"))
        self.assertEqual(len(first), 240)
        one = exporter.export_cj_relative(f"{exporter.FRAMEWORK}/src/{first}", first)
        two = exporter.export_cj_relative(f"{exporter.FRAMEWORK}/src/{second}", second)
        self.assertNotEqual(one, two)
        self.assertEqual(len(one), exporter.MAX_EXPORT_CJ_FILENAME)
        self.assertEqual(len(two), exporter.MAX_EXPORT_CJ_FILENAME)

    def test_export_keeps_the_long_origin_and_a_matching_source_list(self):
        relative = f"demo_support/{'n' * 246}.cj"
        origin = f"{exporter.FRAMEWORK}/src/{relative}"
        exported = exporter.export_cj_relative(origin, relative)
        names = [exported, "windows_application_host.cj"]
        files = {
            f"framework/src/{name}": (f"// {name}\n".encode(),
                                      origin if name == exported
                                      else f"{exporter.FRAMEWORK}/src/{name}")
            for name in names
        }
        files["framework/framework-sources.txt"] = (
            ("\n".join(sorted(names)) + "\n").encode(), "generated")
        files[exporter.VERSION] = (version_bytes(EXPORT_VERSION), "generated")
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "sdk"
            exporter.write_export(files, EXPORT_VERSION, output, False)
            exporter.write_export(files, EXPORT_VERSION, output, True)
            rows = {row["path"]: row for row in exporter.verify_export(output)["files"]}
            self.assertEqual(rows[f"framework/src/{exported}"]["origin"], origin)
            listed = (output / "framework/framework-sources.txt").read_text().splitlines()
            actual = sorted(path.relative_to(output / "framework/src").as_posix()
                            for path in (output / "framework/src").rglob("*")
                            if path.is_file())
            self.assertEqual(listed, actual)
            self.assertEqual(len(listed), len(set(listed)))


class NativeClosureCollectionTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.native = Path(self.tmp.name)
        for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER):
            (self.native / name).write_bytes(f"/* live {name} */\n".encode())
        self.live_data = {
            f"{exporter.NATIVE}/{name}": f"/* live {name} */\n".encode()
            for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER,
                         *exporter.NATIVE_SIBLING_FILES)}
        self.live_data[PUBLIC_HEADER_ORIGIN] = b"/* live public header */\n"
        self.pin_data = dict(self.live_data)

    def collect(self, frozen=True):
        source = FakeSource(self.pin_data, self.live_data, frozen=frozen)
        return source, exporter.collect_native_bridge(source, self.native)

    def test_complete_native_closure_paths_and_origins(self):
        source, files = self.collect()
        expected = {f"native/src/{name}" for name in
                    (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER,
                     *exporter.NATIVE_SIBLING_FILES)}
        expected.add("native/include/cjgui_internal_renderer.h")
        self.assertEqual(set(files), expected)
        self.assertEqual(sum(1 for path in files
                             if path.startswith("native/src/") and path.endswith(".c")), 19)
        self.assertEqual(sum(1 for path in files if path.endswith(".h")), 3)
        for name in exporter.RENDERER_UNITS:
            origin = f"{exporter.NATIVE}/{name}"
            self.assertEqual(files[f"native/src/{name}"], (self.pin_data[origin], origin))
        self.assertEqual(files["native/include/cjgui_internal_renderer.h"],
                         (self.pin_data[PUBLIC_HEADER_ORIGIN], PUBLIC_HEADER_ORIGIN))
        self.assertEqual(set(source.reads), set(self.pin_data))
        self.assertEqual(set(source.live_reads), set(self.live_data))

    def test_test_hooks_and_support_files_are_not_exported(self):
        _, files = self.collect()
        for path in files:
            lowered = path.lower()
            for fragment in ("pharos_windows_app_support", "pharos_windows_abi",
                             "posix_compat", "tests/",
                             "fixture", "hook", "manifest", ".rc"):
                self.assertNotIn(fragment, lowered, path)
            self.assertFalse(path.endswith((".o", ".a")), path)

    def test_same_inputs_produce_stable_files(self):
        _, first = self.collect()
        _, second = self.collect()
        self.assertEqual(first, second)

    def test_revision_mode_refuses_a_changed_live_native_byte(self):
        self.live_data[WIC_ORIGIN] = b"/* locally edited */\n"
        with self.assertRaisesRegex(ValueError, "live native source differs"):
            self.collect()

    def test_revision_mode_refuses_a_changed_live_public_header(self):
        self.live_data[PUBLIC_HEADER_ORIGIN] = b"/* locally edited header */\n"
        with self.assertRaisesRegex(ValueError, "live native source differs"):
            self.collect()

    def test_source_tree_mode_exports_the_live_bytes(self):
        self.pin_data[WIC_ORIGIN] = b"/* stale revision */\n"
        _, files = self.collect(frozen=False)
        self.assertEqual(files["native/src/cjgui_windows_wic.c"][0],
                         self.live_data[WIC_ORIGIN])

    def test_legacy_monolith_and_stray_units_still_refuse(self):
        (self.native / exporter.LEGACY_RENDERER).write_bytes(b"/* legacy */\n")
        with self.assertRaisesRegex(ValueError, "legacy renderer monolith"):
            self.collect()
        (self.native / exporter.LEGACY_RENDERER).unlink()
        (self.native / "cjgui_windows_renderer_extra.c").write_bytes(b"/* extra */\n")
        with self.assertRaisesRegex(ValueError, "unregistered renderer sources"):
            self.collect()


class RendererLiveClosureTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.native = Path(self.tmp.name)
        for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER):
            (self.native / name).write_bytes(f"/* {name} */\n".encode())

    def test_complete_split_closure_is_the_exact_whitelist(self):
        units, header = exporter.renderer_live_closure(self.native)
        self.assertEqual(tuple(units), exporter.RENDERER_UNITS)
        self.assertEqual(len(units), 16)
        self.assertEqual(header, exporter.RENDERER_PRIVATE_HEADER)
        self.assertEqual(list(units), sorted(units))

    def test_missing_unit_is_refused(self):
        (self.native / exporter.RENDERER_UNITS[7]).unlink()
        with self.assertRaisesRegex(ValueError, "renderer split closure is incomplete"):
            exporter.renderer_live_closure(self.native)

    def test_missing_private_header_is_refused(self):
        (self.native / exporter.RENDERER_PRIVATE_HEADER).unlink()
        with self.assertRaisesRegex(ValueError, "renderer split closure is incomplete"):
            exporter.renderer_live_closure(self.native)

    def test_legacy_monolith_is_refused(self):
        (self.native / exporter.LEGACY_RENDERER).write_bytes(b"/* legacy */\n")
        with self.assertRaisesRegex(ValueError, "legacy renderer monolith"):
            exporter.renderer_live_closure(self.native)

    def test_unregistered_renderer_fragment_is_refused(self):
        (self.native / "cjgui_windows_renderer_extra.c").write_bytes(b"/* extra */\n")
        with self.assertRaisesRegex(ValueError, "unregistered renderer sources"):
            exporter.renderer_live_closure(self.native)

    def test_unregistered_renderer_header_is_refused(self):
        (self.native / "cjgui_windows_renderer_fixture_hooks.h").write_bytes(b"/* hooks */\n")
        with self.assertRaisesRegex(ValueError, "unregistered renderer sources"):
            exporter.renderer_live_closure(self.native)

    def test_missing_native_directory_is_refused(self):
        with self.assertRaisesRegex(ValueError, "live native directory is missing"):
            exporter.renderer_live_closure(self.native / "absent")


class RetiredInputsTest(unittest.TestCase):
    def test_backport_files_are_empty_lists(self):
        self.assertEqual(json.loads((HERE / "native-backports.json").read_bytes()), [])
        self.assertEqual(json.loads((HERE / "shared-core-backports.json").read_bytes()), [])

    def test_extra_source_lists_are_retired_empty_placeholders(self):
        self.assertEqual((HERE / "framework-sources-extra.txt").read_bytes(), b"")
        self.assertEqual((HERE / "shared-sources-r17-extra.txt").read_bytes(), b"")

    def test_framework_backports_file_is_left_for_the_physical_exporter(self):
        # The physical diagnostic exporter still reads this historical file;
        # the SDK exporter must not consult it.
        self.assertTrue((HERE / "framework-backports.json").is_file())
        script = Path(exporter.__file__).read_text(encoding="utf-8")
        self.assertNotIn("framework-backports.json", script)


class RendererSourceRecordTest(unittest.TestCase):
    def test_version_record_shape(self):
        record = exporter.renderer_source_record("git_revision")
        self.assertEqual(record["mode"], "git_revision")
        self.assertEqual(record["layout"], "split_v1")
        self.assertEqual(record["units"], sorted(exporter.RENDERER_UNITS))
        self.assertEqual(len(record["units"]), 16)
        self.assertTrue(all(name.endswith(".c") for name in record["units"]))
        self.assertEqual(exporter.renderer_source_record("working_tree")["mode"],
                         "working_tree")


class BuildAppNativeOnlyTest(unittest.TestCase):
    def setUp(self):
        self.text = (HERE / "build_app.ps1").read_text(encoding="utf-8")

    def native_only_block(self):
        start = self.text.index("if ($NativeOnly) {")
        end = self.text.index("} else {", start)
        return self.text[start:end]

    def test_native_only_success_sets_result_zero(self):
        block = self.native_only_block()
        self.assertIn("$record.status = 'native_built'", block)
        self.assertIn("$script:Result = 0", block)
        self.assertLess(block.index("$record.status = 'native_built'"),
                        block.index("$script:Result = 0"))

    def test_failure_and_full_build_exit_semantics_are_unchanged(self):
        self.assertIn("$script:Result = 1", self.text)
        self.assertEqual(self.text.count("$script:Result = 0"), 2)
        catch_start = self.text.index("} catch {\n    $record.status = 'failed'")
        catch_end = self.text.index("} finally {", catch_start)
        self.assertNotIn("$script:Result = 0", self.text[catch_start:catch_end])


class ExportWriteStabilityTest(unittest.TestCase):
    def test_repeated_export_is_byte_stable(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "sdk"
            version = {"profile": "windows-x64-dev-preview", "package": "pkg",
                       "package_version": "test", "source_commit": "pin",
                       "cangjie_sdk": "1.1.5", "skill_version": "v"}
            files = {
                "native/src/a.c": (b"int a;\n", "origin/a.c"),
                "templates/starter/readme.txt": (b"hello\n", "origin/readme.txt"),
                exporter.VERSION: (version_bytes(version), "generated"),
            }
            first = exporter.write_export(files, version, output, False)
            manifest_first = (output / exporter.MANIFEST).read_bytes()
            second = exporter.write_export(files, version, output, True)
            manifest_second = (output / exporter.MANIFEST).read_bytes()
            self.assertEqual(manifest_first, manifest_second)
            self.assertEqual(second["written"], 0)
            self.assertEqual(first["files"], second["files"])
            rows = {row["path"]: row for row in json.loads(manifest_second)["files"]}
            for path, (data, origin) in files.items():
                self.assertEqual(rows[path]["bytes"], len(data))
                self.assertEqual(rows[path]["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(rows[path]["origin"], origin)


EXPORT_VERSION = {"profile": "windows-x64-dev-preview", "package": "pkg",
                  "package_version": "test", "source_commit": "pin",
                  "cangjie_sdk": "1.1.5", "skill_version": "v"}

# The identity fields `source-manifest.json` and `VERSION.json` both record.
IDENTITY_FIELDS = ("profile", "package", "package_version", "source_commit",
                   "cangjie_sdk", "skill_version")


def version_bytes(version):
    """VERSION.json bytes in the exact shape `collect` writes them."""
    return (json.dumps(version, indent=2, ensure_ascii=False) + "\n").encode()


def redigest(lock):
    """Recompute both row digests so a deliberately rewritten manifest stays self-consistent."""
    lock["exported_content_sha256"] = hashlib.sha256(
        "\n".join(f'{row["path"]} {row["sha256"]}' for row in lock["files"]).encode()).hexdigest()
    lock["source_content_sha256"] = hashlib.sha256(
        "\n".join(f'{row["origin"]} {row["sha256"]}' for row in lock["files"]).encode()).hexdigest()
    return lock


def export_files(split):
    """Small export payload shaped like `collect`'s files mapping."""
    files = {
        "native/include/cjgui_internal_renderer.h": (b"/* header */\n", "origin/header.h"),
        "native/src/cjgui_windows_wic.c": (b"/* wic */\n", "origin/wic.c"),
        "templates/starter/readme.txt": (b"hello\n", "origin/readme.txt"),
        exporter.VERSION: (version_bytes(EXPORT_VERSION), "generated"),
    }
    if split:
        files["native/src/cjgui_windows_renderer_kernel.c"] = (b"/* kernel */\n", "origin/kernel.c")
        files["native/src/cjgui_windows_renderer_internal.h"] = (
            b"/* private */\n", "origin/internal.h")
    else:
        files["native/src/cjgui_windows_renderer.c"] = (
            b"/* legacy monolith */\n", "origin/monolith.c")
    return files


def tree_state(root):
    """Every entry below root, including links, for an unchanged-tree assertion."""
    state = {}
    for path in sorted(root.rglob("*")):
        relative = path.relative_to(root).as_posix()
        if path.is_symlink():
            state[relative] = ("link", os.readlink(path))
        elif path.is_file():
            state[relative] = ("file", path.read_bytes())
        else:
            state[relative] = ("dir", None)
    return state


class ReplaceIntegrityTest(unittest.TestCase):
    """`--replace` must refuse a modified package before touching anything."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.output = self.root / "sdk"
        self.old_files = export_files(split=False)
        self.new_files = export_files(split=True)
        exporter.write_export(self.old_files, EXPORT_VERSION, self.output, False)

    def manifest_state(self):
        return json.loads((self.output / exporter.MANIFEST).read_bytes())

    def rewrite_manifest(self, lock):
        (self.output / exporter.MANIFEST).write_bytes(
            (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode())

    def assert_replace_refused(self, pattern):
        before = tree_state(self.output)
        with self.assertRaisesRegex(ValueError, pattern):
            exporter.write_export(self.new_files, EXPORT_VERSION, self.output, True)
        self.assertEqual(tree_state(self.output), before)
        staging = [path.name for path in self.root.iterdir()
                   if path.name.startswith(f".{self.output.name}-")]
        self.assertEqual(staging, [])

    def test_same_name_edit_of_retired_monolith_is_refused(self):
        path = self.output / "native/src/cjgui_windows_renderer.c"
        tampered = path.read_bytes().replace(b"legacy", b"LEGACY")
        path.write_bytes(tampered)
        manifest = (self.output / exporter.MANIFEST).read_bytes()
        self.assert_replace_refused("output entry content changed")
        self.assertEqual(path.read_bytes(), tampered)
        self.assertEqual((self.output / exporter.MANIFEST).read_bytes(), manifest)
        self.assertFalse((self.output / "native/src/cjgui_windows_renderer_kernel.c").exists())

    def test_size_change_of_a_manifest_member_is_refused(self):
        (self.output / "templates/starter/readme.txt").write_bytes(b"hello\n\n")
        self.assert_replace_refused("output entry size changed")

    def test_extra_file_is_refused(self):
        rogue = self.output / "native/src/rogue_extra.c"
        rogue.write_bytes(b"/* rogue */\n")
        self.assert_replace_refused("output contents were edited")
        self.assertEqual(rogue.read_bytes(), b"/* rogue */\n")

    def test_extra_directory_is_refused(self):
        (self.output / "native/empty").mkdir()
        self.assert_replace_refused("output directories were edited")

    def test_symlink_member_is_refused(self):
        link = self.output / "native/src/linked.c"
        try:
            os.symlink("cjgui_windows_wic.c", link)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        self.assert_replace_refused("output contains a symbolic link")
        self.assertTrue(link.is_symlink())

    def test_symlinked_manifest_is_refused(self):
        manifest = self.output / exporter.MANIFEST
        real = self.root / "manifest.json"
        manifest.rename(real)
        try:
            os.symlink(real, manifest)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        self.assert_replace_refused("output contains a symbolic link")
        self.assertTrue(manifest.is_symlink())

    def test_symlink_output_root_is_refused(self):
        link = self.root / "sdk-link"
        try:
            os.symlink(self.output, link)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        before = tree_state(self.output)
        with self.assertRaisesRegex(ValueError, "output must not be a symbolic link"):
            exporter.write_export(self.new_files, EXPORT_VERSION, link, True)
        self.assertEqual(tree_state(self.output), before)

    def move_export_behind_real(self):
        """Move the setUp export to `real/sdk` so an alias can point at it."""
        real = self.root / "real"
        real.mkdir()
        sdk = real / "sdk"
        shutil.move(str(self.output), str(sdk))
        return real, sdk

    def run_cli(self, output):
        """Run main() in-process; collect() must not run for a refused output."""
        def forbidden_collect(*args, **kwargs):
            raise AssertionError("collect() ran before the output path was validated")

        argv = [str(exporter.__file__), "--output", str(output), "--replace"]
        with mock.patch.object(exporter, "collect", forbidden_collect), \
                mock.patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(io.StringIO()):
            return exporter.main()

    def test_ancestor_posix_symlink_is_refused_by_cli_and_writer(self):
        real, sdk = self.move_export_behind_real()
        before = tree_state(sdk)
        manifest_before = (sdk / exporter.MANIFEST).read_bytes()
        parent_link = self.root / "parent-link"
        try:
            os.symlink(real, parent_link, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        link_output = parent_link / "sdk"
        with self.assertRaisesRegex(ValueError, "traverse a symbolic link or junction"):
            exporter.write_export(self.new_files, EXPORT_VERSION, link_output, True)
        with self.assertRaisesRegex(ValueError, "traverse a symbolic link or junction"):
            self.run_cli(link_output)
        self.assertEqual(tree_state(sdk), before)
        self.assertEqual((sdk / exporter.MANIFEST).read_bytes(), manifest_before)

    def test_ancestor_symlink_with_dotdot_is_refused(self):
        real, sdk = self.move_export_behind_real()
        before = tree_state(sdk)
        parent_link = self.root / "parent-link"
        try:
            os.symlink(real, parent_link, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        # Physically this resolves to real/sdk, but the `parent-link` prefix
        # must be refused before `..` is collapsed by resolve().
        dotdot_output = parent_link / ".." / "real" / "sdk"
        with self.assertRaisesRegex(ValueError, "traverse a symbolic link or junction"):
            exporter.write_export(self.new_files, EXPORT_VERSION, dotdot_output, True)
        with self.assertRaisesRegex(ValueError, "traverse a symbolic link or junction"):
            self.run_cli(dotdot_output)
        self.assertEqual(tree_state(sdk), before)

    def test_modeled_windows_junction_on_leaf_and_ancestor_is_refused_by_cli(self):
        real, sdk = self.move_export_behind_real()
        before = tree_state(sdk)
        manifest_before = (sdk / exporter.MANIFEST).read_bytes()
        leaf = self.root / "sdk-link"
        ancestor = self.root / "parent-junction"
        try:
            os.symlink(sdk, leaf, target_is_directory=True)
            os.symlink(real, ancestor, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        # Model the Windows property of a directory junction: resolvable alias,
        # is_symlink() false, FILE_ATTRIBUTE_REPARSE_POINT on the non-following
        # stat. The CLI must refuse both the leaf and the ancestor before
        # resolve() hands the real target to write_export().
        junctions = {leaf, ancestor}
        original_is_symlink = Path.is_symlink
        original_stat = Path.stat

        def modeled_is_symlink(path):
            return False if path in junctions else original_is_symlink(path)

        def modeled_stat(path, *, follow_symlinks=True):
            if path in junctions and not follow_symlinks:
                return mock.Mock(st_file_attributes=exporter.FILE_ATTRIBUTE_REPARSE_POINT)
            return original_stat(path, follow_symlinks=follow_symlinks)

        def forbidden_resolve(path, *args, **kwargs):
            raise AssertionError("output.resolve() ran before the link check")

        with mock.patch.object(Path, "is_symlink", modeled_is_symlink), \
                mock.patch.object(Path, "stat", modeled_stat), \
                mock.patch.object(Path, "resolve", forbidden_resolve):
            for target in (leaf, ancestor / "sdk"):
                with self.assertRaisesRegex(ValueError, "symbolic link"):
                    self.run_cli(target)
        self.assertEqual(tree_state(sdk), before)
        self.assertEqual((sdk / exporter.MANIFEST).read_bytes(), manifest_before)
        self.assertTrue(leaf.is_symlink())
        self.assertTrue(ancestor.is_symlink())

    def test_normal_replace_inside_macos_temporary_directory_still_succeeds(self):
        root = Path(self.tmp.name)
        if sys.platform == "darwin" and root.parts[1] in ("var", "tmp"):
            alias = Path("/") / root.parts[1]
            self.assertEqual(os.readlink(alias), f"private/{alias.name}")
            self.assertTrue(exporter._is_macos_system_root_alias(alias))
        with mock.patch.object(exporter, "collect",
                               return_value=(self.new_files, EXPORT_VERSION)), \
                contextlib.redirect_stdout(io.StringIO()):
            argv = [str(exporter.__file__), "--output", str(self.output), "--replace"]
            with mock.patch.object(sys, "argv", argv):
                self.assertEqual(exporter.main(), 0)
        self.assertFalse((self.output / "native/src/cjgui_windows_renderer.c").exists())
        for path, (data, _) in self.new_files.items():
            self.assertEqual((self.output / path).read_bytes(), data, path)
        self.assertEqual(exporter.verify_export(self.output)["package_version"], "test")

    def test_macos_system_alias_followed_by_dotdot_still_validates_real_target_ancestors(self):
        """A system alias must step into its real target before a following `..`.

        `/tmp` is only a link to `private/tmp`; the kernel resolves `/tmp/..`
        to `private`, not `/`. The lexical walk has to mirror that, or a
        `..` after the alias escapes the real directory and a user link on the
        real target slips through to `resolve()`.
        """
        sandbox = self.root
        system_alias = sandbox / "tmp"
        try:
            os.symlink("private/tmp", system_alias, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        (sandbox / "private/tmp").mkdir(parents=True)
        real = sandbox / "private/other/real"
        real.mkdir(parents=True)
        sdk = real / "sdk"
        shutil.move(str(self.output), str(sdk))
        parent_link = sandbox / "private/other/parent-link"
        os.symlink(real, parent_link, target_is_directory=True)
        before = tree_state(sdk)
        manifest_before = (sdk / exporter.MANIFEST).read_bytes()

        original_alias_check = exporter._is_macos_system_root_alias

        def project_system_exception(path):
            return original_alias_check(path) or (
                path.is_symlink() and os.readlink(path) == "private/tmp"
                and path.samefile(system_alias))

        with mock.patch.object(exporter, "_is_macos_system_root_alias",
                               project_system_exception):
            bypass = system_alias / ".." / "other" / "parent-link" / "sdk"
            self.assertTrue(bypass.resolve(strict=True).samefile(sdk))
            with self.assertRaisesRegex(ValueError,
                                        "traverse a symbolic link or junction"):
                exporter.write_export(self.new_files, EXPORT_VERSION, bypass, True)
            with self.assertRaisesRegex(ValueError,
                                        "traverse a symbolic link or junction"):
                self.run_cli(bypass)
            self.assertEqual(tree_state(sdk), before)
            self.assertEqual((sdk / exporter.MANIFEST).read_bytes(), manifest_before)

            # The same alias jump without a user link is legal and must land
            # on the real target rather than being refused.
            positive = system_alias / ".." / "tmp" / "real" / "sdk"
            positive_sdk = sandbox / "private/tmp/real/sdk"
            positive_sdk.parent.mkdir(parents=True)
            exporter.write_export(self.old_files, EXPORT_VERSION, positive_sdk, False)
            self.assertTrue(positive.resolve(strict=True).samefile(positive_sdk))
            exporter.write_export(self.new_files, EXPORT_VERSION, positive, True)
            self.assertFalse((positive_sdk / "native/src/cjgui_windows_renderer.c").exists())
            for path, (data, _) in self.new_files.items():
                self.assertEqual((positive_sdk / path).read_bytes(), data, path)
            with mock.patch.object(exporter, "collect",
                                   return_value=(self.old_files, EXPORT_VERSION)), \
                    contextlib.redirect_stdout(io.StringIO()):
                argv = [str(exporter.__file__), "--output", str(positive), "--replace"]
                with mock.patch.object(sys, "argv", argv):
                    self.assertEqual(exporter.main(), 0)
            self.assertEqual(exporter.verify_export(positive_sdk)["package_version"], "test")
            for path, (data, _) in self.old_files.items():
                self.assertEqual((positive_sdk / path).read_bytes(), data, path)

    def test_relative_output_is_validated_from_the_working_directory(self):
        ancestor = self.root / "relative-parent-link"
        try:
            os.symlink(self.root, ancestor, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("platform cannot create symbolic links")
        previous = Path.cwd()
        os.chdir(self.root)
        try:
            exporter._validate_output_path(Path("sdk"))
            with self.assertRaisesRegex(ValueError, "traverse a symbolic link or junction"):
                exporter._validate_output_path(Path("relative-parent-link") / "sdk")
        finally:
            os.chdir(previous)

    def test_invalid_manifest_json_is_refused(self):
        (self.output / exporter.MANIFEST).write_bytes(b"{not json")
        self.assert_replace_refused("not valid JSON")

    def test_manifest_missing_field_is_refused(self):
        lock = self.manifest_state()
        del lock["skill_version"]
        self.rewrite_manifest(lock)
        self.assert_replace_refused("output manifest is missing fields")

    def test_manifest_duplicate_path_is_refused(self):
        lock = self.manifest_state()
        lock["files"].append(dict(lock["files"][0]))
        self.rewrite_manifest(lock)
        self.assert_replace_refused("output manifest repeats a path")

    def test_manifest_row_digest_edit_is_refused(self):
        lock = self.manifest_state()
        lock["files"][0]["sha256"] = "0" * 64
        self.rewrite_manifest(lock)
        self.assert_replace_refused("exported_content_sha256 does not match")

    def test_manifest_listing_itself_is_refused(self):
        lock = self.manifest_state()
        lock["files"].append({"path": exporter.MANIFEST, "bytes": 1,
                              "sha256": "0" * 64, "origin": "x"})
        self.rewrite_manifest(lock)
        self.assert_replace_refused("output manifest lists itself")

    def test_intact_single_file_export_upgrades_to_split(self):
        monolith = self.output / "native/src/cjgui_windows_renderer.c"
        self.assertTrue(monolith.is_file())
        result = exporter.write_export(self.new_files, EXPORT_VERSION, self.output, True)
        self.assertFalse(monolith.exists())
        for path, (data, _) in self.new_files.items():
            self.assertEqual((self.output / path).read_bytes(), data, path)
        expected_written = sum(1 for path, (data, _) in self.new_files.items()
                               if self.old_files.get(path, (None,))[0] != data)
        self.assertEqual(result["written"], expected_written)
        self.assertEqual(result["files"], len(self.new_files))
        lock = exporter.verify_export(self.output)
        self.assertEqual({row["path"] for row in lock["files"]}, set(self.new_files))
        self.assertEqual(sorted(path.name for path in self.root.iterdir()), ["sdk"])

    def run_cli_replacing(self):
        """Run main() to completion; collect() stands in for the repository scan."""
        argv = [str(exporter.__file__), "--output", str(self.output), "--replace"]
        with mock.patch.object(exporter, "collect",
                               return_value=(self.new_files, EXPORT_VERSION)), \
                mock.patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(io.StringIO()):
            return exporter.main()

    def assert_both_entries_refused(self, pattern):
        """Direct write_export() and CLI main() must both refuse and touch nothing."""
        before = tree_state(self.output)
        with self.assertRaisesRegex(ValueError, pattern):
            exporter.write_export(self.new_files, EXPORT_VERSION, self.output, True)
        self.assertEqual(tree_state(self.output), before)
        with self.assertRaisesRegex(ValueError, pattern):
            self.run_cli_replacing()
        self.assertEqual(tree_state(self.output), before)
        staging = [path.name for path in self.root.iterdir()
                   if path.name.startswith(f".{self.output.name}-")]
        self.assertEqual(staging, [])

    def tamper_identity(self, field):
        """Edit one byte of a manifest identity value, like the W2.7-Astra R2 sample."""
        raw = (self.output / exporter.MANIFEST).read_bytes()
        value = json.loads(raw)[field]
        replacement = value[:-1] + ("0" if value[-1] != "0" else "1")
        altered = raw.replace(json.dumps(value).encode(), json.dumps(replacement).encode(), 1)
        self.assertEqual(len(altered), len(raw))
        self.assertEqual(sum(a != b for a, b in zip(raw, altered)), 1)
        self.assertEqual(json.loads(altered)[field], replacement)
        (self.output / exporter.MANIFEST).write_bytes(altered)
        return altered

    def test_single_byte_identity_edits_are_refused_by_writer_and_cli(self):
        """R2 blocker: a one-byte manifest edit passed every pre-existing check.

        `VERSION.json` keeps its recorded bytes and the two row digests stay
        valid because they only cover the file rows, so only a cross-check of
        the two identity records can catch the contradiction.
        """
        original_manifest = (self.output / exporter.MANIFEST).read_bytes()
        original_version = (self.output / exporter.VERSION).read_bytes()
        self.assertEqual(original_version, version_bytes(EXPORT_VERSION))
        for field in IDENTITY_FIELDS:
            with self.subTest(field=field):
                altered = self.tamper_identity(field)
                self.assertEqual((self.output / exporter.VERSION).read_bytes(), original_version)
                self.assert_both_entries_refused(
                    f"output manifest {field} does not match {exporter.VERSION}")
                self.assertEqual((self.output / exporter.MANIFEST).read_bytes(), altered)
                self.assertTrue((self.output / "native/src/cjgui_windows_renderer.c").is_file())
                (self.output / exporter.MANIFEST).write_bytes(original_manifest)

    def test_version_record_identity_fields_must_match_the_manifest(self):
        """Missing, mistyped or different VERSION.json fields are refused too."""
        original_manifest = (self.output / exporter.MANIFEST).read_bytes()
        original_version = (self.output / exporter.VERSION).read_bytes()

        def drop(document):
            document.pop("skill_version")

        def mistype(document):
            document["skill_version"] = 9

        def relabel(document):
            document["skill_version"] = "other"

        for label, edit in (("missing", drop), ("mistyped", mistype), ("different", relabel)):
            with self.subTest(label=label):
                document = json.loads(original_version)
                edit(document)
                payload = (json.dumps(document, indent=2, ensure_ascii=False) + "\n").encode()
                (self.output / exporter.VERSION).write_bytes(payload)
                lock = json.loads(original_manifest)
                row = next(row for row in lock["files"] if row["path"] == exporter.VERSION)
                row["bytes"] = len(payload)
                row["sha256"] = hashlib.sha256(payload).hexdigest()
                redigest(lock)
                self.rewrite_manifest(lock)
                self.assert_both_entries_refused(
                    f"output manifest skill_version does not match {exporter.VERSION}")
                (self.output / exporter.MANIFEST).write_bytes(original_manifest)
                (self.output / exporter.VERSION).write_bytes(original_version)

    def test_manifest_without_version_record_is_refused(self):
        """A manifest that never listed VERSION.json is refused even when self-consistent."""
        lock = self.manifest_state()
        lock["files"] = [row for row in lock["files"] if row["path"] != exporter.VERSION]
        redigest(lock)
        self.rewrite_manifest(lock)
        (self.output / exporter.VERSION).unlink()
        self.assert_both_entries_refused(
            f"output manifest is missing {exporter.VERSION}")

    def test_version_record_that_is_not_a_json_object_is_refused(self):
        """Bytes/SHA may agree with the row and VERSION.json still be unusable."""
        original_manifest = (self.output / exporter.MANIFEST).read_bytes()
        original_version = (self.output / exporter.VERSION).read_bytes()
        for payload in (b"[1, 2]\n", b"{not json\n", b"\xff\xfe\n"):
            with self.subTest(payload=payload):
                (self.output / exporter.VERSION).write_bytes(payload)
                lock = json.loads(original_manifest)
                row = next(row for row in lock["files"] if row["path"] == exporter.VERSION)
                row["bytes"] = len(payload)
                row["sha256"] = hashlib.sha256(payload).hexdigest()
                redigest(lock)
                self.rewrite_manifest(lock)
                self.assert_both_entries_refused(
                    f"output {exporter.VERSION} is not a valid JSON object")
                (self.output / exporter.MANIFEST).write_bytes(original_manifest)
                (self.output / exporter.VERSION).write_bytes(original_version)

    def test_intact_old_export_still_upgrades_by_cli(self):
        """A self-consistent old single-file export must keep upgrading via --replace."""
        self.assertEqual(json.loads((self.output / exporter.VERSION).read_bytes()), EXPORT_VERSION)
        self.assertEqual(self.manifest_state()["package_version"], EXPORT_VERSION["package_version"])
        self.assertTrue((self.output / "native/src/cjgui_windows_renderer.c").is_file())
        self.assertEqual(self.run_cli_replacing(), 0)
        self.assertFalse((self.output / "native/src/cjgui_windows_renderer.c").exists())
        for path, (data, _) in self.new_files.items():
            self.assertEqual((self.output / path).read_bytes(), data, path)
        self.assertEqual(exporter.verify_export(self.output)["package_version"],
                         EXPORT_VERSION["package_version"])
        self.assertEqual(sorted(path.name for path in self.root.iterdir()), ["sdk"])


ASTRA_LONG_NAME = (
    "runtime_renderer_visible_window_nsapplication_shared_application_cjgui_owned_singleton_"
    "lifecycle_main_thread_headless_fail_closed_evidence_probe_first_slice.cj")
ASTRA_LONG_ORIGIN = f"{exporter.FRAMEWORK}/src/{ASTRA_LONG_NAME}"
ASTRA_SHORT_NAME = exporter.export_cj_relative(ASTRA_LONG_ORIGIN, ASTRA_LONG_NAME)
ASTRA_UPPER_NAME = ASTRA_SHORT_NAME[:-3].upper() + ".cj"


def build_minimal_export_repo(root):
    """A tiny git repo shaped like this checkout, for real-CLI export runs."""
    repo = root / "repo"
    scripts = repo / exporter.FRAMEWORK / "platforms/windows/scripts"
    scripts.mkdir(parents=True)
    shutil.copy2(HERE / "export_windows_sdk.py", scripts / "export_windows_sdk.py")
    framework = repo / exporter.FRAMEWORK
    (framework / "src").mkdir(parents=True)
    (framework / "src/alpha.cj").write_bytes(b"// alpha\n")
    shared = repo / exporter.SHARED
    (shared / "src").mkdir(parents=True)
    (shared / "src/core.cj").write_bytes(b"// core\n")
    (shared / "cjpm.toml").write_bytes(b'[package]\ncjc-version = "1.1.3"\nname = "core"\n')
    for name in exporter.SHARED_PUBLIC_FILES:
        (shared / name).write_bytes(b"// public entry\n")
    rule = repo / exporter.RULE_SET
    (rule / "src").mkdir(parents=True)
    (rule / "src/app.cj").write_bytes(b"// app\n")
    (rule / "cjpm.toml").write_bytes(
        b'[package]\ncjc-version = "1.1.3"\nname = "app"\n\n[dependencies]\n'
        b'cjgui_shared_operation_core = { path = "../../shared_operation_core" }\n')
    native = repo / exporter.NATIVE
    native.mkdir(parents=True)
    for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER,
                 *exporter.NATIVE_SIBLING_FILES):
        (native / name).write_bytes(f"/* {name} */\n".encode())
    (repo / "runtime/cjgui/native").mkdir(parents=True)
    (repo / "runtime/cjgui/native/cjgui_internal_renderer.h").write_bytes(b"/* header */\n")
    skill = repo / exporter.SKILL
    skill.mkdir(parents=True)
    (skill / "SKILL.md").write_bytes(b'---\nskill-version: "test"\n---\n')
    for name in ("create_app.ps1", "build_app.ps1", "run_app.ps1"):
        (scripts / name).write_bytes(b"# placeholder\n")
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=test", "-c", "user.email=t@t",
                    "commit", "-q", "--allow-empty", "-m", "init"], check=True)
    return repo


def build_case_sensitive_root(root):
    """A directory where names equal under Unicode case folding coexist.

    The default macOS volume folds U+03C2 into U+03C3, so a real
    `--source-tree` run cannot see both origins without a case-sensitive APFS
    image; Linux filesystems are already case-sensitive. The caller detaches
    the image before the temporary directory is removed.
    """
    if sys.platform != "darwin":
        return root
    image = root / "case-sensitive.dmg"
    mount = root / "case-sensitive"
    mount.mkdir()
    subprocess.run(["hdiutil", "create", "-size", "64m", "-fs", "Case-sensitive APFS",
                    "-volname", "cjgui-w3-case", str(image)],
                   check=True, capture_output=True)
    subprocess.run(["hdiutil", "attach", str(image), "-mountpoint", str(mount),
                    "-nobrowse", "-quiet"], check=True, capture_output=True)
    return mount


class CaseFoldCollisionTest(unittest.TestCase):
    """W3.7-Astra: case-folded export paths must be refused before any write."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()

    def run_cli(self, repo, *args):
        script = repo / exporter.FRAMEWORK / "platforms/windows/scripts/export_windows_sdk.py"
        return subprocess.run([sys.executable, "-B", str(script), "--source-tree", *args],
                              capture_output=True, text=True, cwd=str(repo))

    @staticmethod
    def tree_digests(root):
        return {path.relative_to(root).as_posix():
                (path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())
                for path in root.rglob("*") if path.is_file()}

    def test_astra_counterexample_refuses_first_export_and_replace(self):
        """A shortened 159-character name plus its uppercase twin must refuse."""
        self.assertEqual(len(ASTRA_LONG_NAME), 159)
        self.assertTrue(ASTRA_SHORT_NAME.endswith("__8e490340179f.cj"), ASTRA_SHORT_NAME)
        self.assertEqual(len(ASTRA_SHORT_NAME), exporter.MAX_EXPORT_CJ_FILENAME)
        self.assertEqual(len(ASTRA_UPPER_NAME), exporter.MAX_EXPORT_CJ_FILENAME)
        self.assertEqual(ASTRA_SHORT_NAME.lower(), ASTRA_UPPER_NAME.lower())
        self.assertNotEqual(ASTRA_SHORT_NAME, ASTRA_UPPER_NAME)
        upper_origin = f"{exporter.FRAMEWORK}/src/{ASTRA_UPPER_NAME}"

        repo = build_minimal_export_repo(self.root)
        output = self.root / "baseline-sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(output)
        before = self.tree_digests(output)
        self.assertGreater(len(before), 10)

        src = repo / exporter.FRAMEWORK / "src"
        (src / ASTRA_LONG_NAME).write_bytes(b"// 159-character source name\n")
        (src / ASTRA_UPPER_NAME).write_bytes(b"// uppercase shortened stem\n")

        fresh = self.root / "fresh-sdk"
        result = self.run_cli(repo, "--output", str(fresh))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(ASTRA_LONG_ORIGIN, result.stderr)
        self.assertIn(upper_origin, result.stderr)
        self.assertFalse(fresh.exists())

        result = self.run_cli(repo, "--output", str(output), "--replace")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(ASTRA_LONG_ORIGIN, result.stderr)
        self.assertIn(upper_origin, result.stderr)
        self.assertEqual(self.tree_digests(output), before)
        exporter.verify_export(output)

    def test_exact_same_destination_reports_both_origins_and_keeps_old_package(self):
        """The 159-character name plus the verbatim shortened name share one dest."""
        self.assertEqual(len(ASTRA_LONG_NAME), 159)
        self.assertEqual(len(ASTRA_SHORT_NAME), exporter.MAX_EXPORT_CJ_FILENAME)
        self.assertEqual(ASTRA_SHORT_NAME, exporter.export_cj_relative(
            ASTRA_LONG_ORIGIN, ASTRA_LONG_NAME))
        short_origin = f"{exporter.FRAMEWORK}/src/{ASTRA_SHORT_NAME}"

        repo = build_minimal_export_repo(self.root)
        output = self.root / "baseline-sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(output)
        before = self.tree_digests(output)

        src = repo / exporter.FRAMEWORK / "src"
        (src / ASTRA_LONG_NAME).write_bytes(b"// long source\n")
        (src / ASTRA_SHORT_NAME).write_bytes(b"// shortened source\n")

        fresh = self.root / "fresh-sdk"
        result = self.run_cli(repo, "--output", str(fresh))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(ASTRA_LONG_ORIGIN, result.stderr)
        self.assertIn(short_origin, result.stderr)
        self.assertFalse(fresh.exists())

        result = self.run_cli(repo, "--output", str(output), "--replace")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(ASTRA_LONG_ORIGIN, result.stderr)
        self.assertIn(short_origin, result.stderr)
        self.assertEqual(self.tree_digests(output), before)
        exporter.verify_export(output)

    def test_unicode_casefold_pair_is_refused_before_any_write(self):
        """U+03C2 and U+03C3 agree on casefold() but not on lower()."""
        self.assertNotEqual("sol_ς".lower(), "sol_σ".lower())
        self.assertEqual("sol_ς".casefold(), "sol_σ".casefold())
        root = build_case_sensitive_root(self.root)
        if root != self.root:
            self.addCleanup(subprocess.run, ["hdiutil", "detach", str(root), "-quiet"],
                            capture_output=True)
        repo = build_minimal_export_repo(root)
        output = self.root / "baseline-sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(output)
        before = self.tree_digests(output)

        src = repo / exporter.FRAMEWORK / "src"
        final_sigma = src / "sol_ς.cj"
        sigma = src / "sol_σ.cj"
        final_sigma.write_bytes(b"// final sigma\n")
        sigma.write_bytes(b"// sigma\n")
        self.assertTrue(final_sigma.is_file() and sigma.is_file())
        self.assertEqual(len(list(src.glob("sol_*.cj"))), 2)
        final_origin = f"{exporter.FRAMEWORK}/src/sol_ς.cj"
        origin = f"{exporter.FRAMEWORK}/src/sol_σ.cj"

        fresh = self.root / "fresh-sdk"
        result = self.run_cli(repo, "--output", str(fresh))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(final_origin, result.stderr)
        self.assertIn(origin, result.stderr)
        self.assertFalse(fresh.exists())
        self.assertEqual(self.tree_digests(output), before)

        result = self.run_cli(repo, "--output", str(output), "--replace")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(final_origin, result.stderr)
        self.assertIn(origin, result.stderr)
        self.assertEqual(self.tree_digests(output), before)
        exporter.verify_export(output)

    def test_windows_tail_dot_alias_is_refused_before_any_write(self):
        """`sol_alias.md.` is the same normal Windows path as `sol_alias.md`."""
        repo = build_minimal_export_repo(self.root)
        output = self.root / "baseline-sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(output)
        before = self.tree_digests(output)

        docs = repo / exporter.DOCS
        docs.mkdir(parents=True)
        alias = docs / "sol_alias.md"
        tail = docs / "sol_alias.md."
        alias.write_bytes(b"original\n")
        tail.write_bytes(b"alias\n")
        self.assertTrue(tail.is_file())
        origin = f"{exporter.DOCS}/sol_alias.md"
        tail_origin = f"{exporter.DOCS}/sol_alias.md."

        fresh = self.root / "fresh-sdk"
        result = self.run_cli(repo, "--output", str(fresh))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(origin, result.stderr)
        self.assertIn(tail_origin, result.stderr)
        self.assertFalse(fresh.exists())
        self.assertEqual(self.tree_digests(output), before)

        result = self.run_cli(repo, "--output", str(output), "--replace")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(origin, result.stderr)
        self.assertIn(tail_origin, result.stderr)
        self.assertEqual(self.tree_digests(output), before)
        exporter.verify_export(output)

        alias.unlink()
        tail.write_bytes(b"alias only\n")
        lone = self.root / "lone-sdk"
        result = self.run_cli(repo, "--output", str(lone))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(tail_origin, result.stderr)
        self.assertIn("not a valid Windows path", result.stderr)
        self.assertFalse(lone.exists())
        self.assertEqual(self.tree_digests(output), before)


class CaseFoldPathRefusalTest(unittest.TestCase):
    """Short-name and parent-directory case conflicts are refused before writes."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.output = self.root / "sdk"
        exporter.write_export(export_files(split=False), EXPORT_VERSION, self.output, False)
        self.before = tree_state(self.output)

    def colliding_files(self, first, second):
        return {first: (b"// first\n", f"origin/{first}"),
                second: (b"// second\n", f"origin/{second}"),
                exporter.VERSION: (version_bytes(EXPORT_VERSION), "generated")}

    def test_short_name_and_parent_directory_case_conflicts_are_refused(self):
        pairs = (("src/Alpha.cj", "src/alpha.cj"),
                 ("src/Demo_Sub/item.cj", "src/demo_sub/ITEM.cj"),
                 ("src/demo_support", "src/Demo_Support/a.cj"))
        for first, second in pairs:
            with self.subTest(pair=(first, second)):
                with self.assertRaisesRegex(ValueError, "collide ignoring case") as raised:
                    exporter.write_export(self.colliding_files(first, second),
                                          EXPORT_VERSION, self.output, True)
                message = str(raised.exception)
                self.assertIn(f"origin/{first}", message)
                self.assertIn(f"origin/{second}", message)
                self.assertEqual(tree_state(self.output), self.before)

    def test_manifest_name_collision_is_refused_before_write(self):
        files = {"SOURCE-MANIFEST.JSON": (b"{}\n", "origin/manifest"),
                 exporter.VERSION: (version_bytes(EXPORT_VERSION), "generated")}
        with self.assertRaisesRegex(ValueError, "collides with source-manifest.json"):
            exporter.write_export(files, EXPORT_VERSION, self.output, True)
        self.assertEqual(tree_state(self.output), self.before)

    def test_same_name_in_different_subdirectories_is_allowed(self):
        files = {
            "sub_a/shared_name.cj": (b"// a\n", "origin/sub_a/shared_name.cj"),
            "sub_b/shared_name.cj": (b"// b\n", "origin/sub_b/shared_name.cj"),
            exporter.VERSION: (version_bytes(EXPORT_VERSION), "generated"),
        }
        output = self.root / "positive"
        exporter.write_export(files, EXPORT_VERSION, output, False)
        rows = {row["path"]: row for row in exporter.verify_export(output)["files"]}
        for path, (data, origin) in files.items():
            self.assertEqual((output / path).read_bytes(), data, path)
            self.assertEqual(rows[path]["origin"], origin, path)

    def test_verify_export_refuses_case_folded_duplicate_rows(self):
        lock = json.loads((self.output / exporter.MANIFEST).read_bytes())
        row = next(row for row in lock["files"]
                   if row["path"] == "native/src/cjgui_windows_wic.c")
        lock["files"].append(dict(row, path=row["path"].upper()))
        redigest(lock)
        (self.output / exporter.MANIFEST).write_bytes(
            (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode())
        with self.assertRaisesRegex(ValueError, "repeats a path ignoring case"):
            exporter.verify_export(self.output)

    def test_verify_export_refuses_unicode_and_tail_alias_duplicate_rows(self):
        """Manifest rows must obey the same independent fold and alias maps."""
        original = (self.output / exporter.MANIFEST).read_bytes()
        lock = json.loads(original)
        sample = dict(lock["files"][0])
        for first, second in (("docs/sol_ς.cj", "docs/sol_σ.cj"),
                              ("docs/sol_alias.md", "docs/sol_alias.md.")):
            with self.subTest(pair=(first, second)):
                altered = dict(lock, files=lock["files"] + [dict(sample, path=first),
                                                            dict(sample, path=second)])
                redigest(altered)
                (self.output / exporter.MANIFEST).write_bytes(
                    (json.dumps(altered, indent=2, ensure_ascii=False) + "\n").encode())
                with self.assertRaisesRegex(ValueError, "repeats a path ignoring case"):
                    exporter.verify_export(self.output)
        (self.output / exporter.MANIFEST).write_bytes(original)


_ALIGNMENT_GATE = None


def load_alignment_gate():
    """Load `test_wave3_core_alignment.py` once; it is a script, not a package."""
    global _ALIGNMENT_GATE
    if _ALIGNMENT_GATE is None:
        spec = importlib.util.spec_from_file_location(
            "wave3_core_alignment_for_sdk_tests", HERE / "test_wave3_core_alignment.py")
        _ALIGNMENT_GATE = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(_ALIGNMENT_GATE)
    return _ALIGNMENT_GATE


def sdk_filename_gate_failures(sdk):
    """Return the Wave 3 gate's FAIL rows for one SDK, without printing them."""
    gate_module = load_alignment_gate()
    gate = gate_module.Gate()
    with contextlib.redirect_stdout(io.StringIO()):
        gate_module.check_sdk_filenames(sdk, gate)
    return gate.failed


class PathTreeCaseSensitiveTest(unittest.TestCase):
    """W3.7-Tail-Fix-3: parent-directory spellings belong to the path tree."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()

    def case_sensitive_root(self):
        root = build_case_sensitive_root(self.root)
        if root != self.root:
            self.addCleanup(subprocess.run, ["hdiutil", "detach", str(root), "-quiet"],
                            capture_output=True)
        return root

    def run_cli(self, repo, *args):
        script = repo / exporter.FRAMEWORK / "platforms/windows/scripts/export_windows_sdk.py"
        return subprocess.run([sys.executable, "-B", str(script), "--source-tree", *args],
                              capture_output=True, text=True, cwd=str(repo))

    @staticmethod
    def tree_digests(root):
        return {path.relative_to(root).as_posix():
                (path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())
                for path in root.rglob("*") if path.is_file()}

    def test_cli_refuses_parent_only_case_conflict_before_any_write(self):
        """`SolCase/a.cj` and `solcase/b.cj` share no leaf but collide as parents."""
        repo = build_minimal_export_repo(self.case_sensitive_root())
        output = self.root / "baseline-sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(output)
        before = self.tree_digests(output)

        src = repo / exporter.FRAMEWORK / "src"
        (src / "SolCase").mkdir()
        (src / "solcase").mkdir()
        (src / "SolCase/a.cj").write_bytes(b"// upper-case parent\n")
        (src / "solcase/b.cj").write_bytes(b"// lower-case parent\n")
        upper_origin = f"{exporter.FRAMEWORK}/src/SolCase/a.cj"
        lower_origin = f"{exporter.FRAMEWORK}/src/solcase/b.cj"

        fresh = self.root / "fresh-sdk"
        result = self.run_cli(repo, "--output", str(fresh))
        self.assertNotEqual(result.returncode, 0)
        for text in (upper_origin, lower_origin, "SolCase", "solcase"):
            self.assertIn(text, result.stderr)
        self.assertFalse(fresh.exists())
        self.assertEqual(self.tree_digests(output), before)

        result = self.run_cli(repo, "--output", str(output), "--replace")
        self.assertNotEqual(result.returncode, 0)
        for text in (upper_origin, lower_origin, "SolCase", "solcase"):
            self.assertIn(text, result.stderr)
        self.assertEqual(self.tree_digests(output), before)
        exporter.verify_export(output)

    def test_same_leaf_in_distinct_directories_passes_cli_verify_and_gate(self):
        repo = build_minimal_export_repo(self.root)
        src = repo / exporter.FRAMEWORK / "src"
        (src / "sub_a").mkdir()
        (src / "sub_b").mkdir()
        (src / "sub_a/shared_name.cj").write_bytes(b"// a\n")
        (src / "sub_b/shared_name.cj").write_bytes(b"// b\n")
        (src / "sub_a/f1.cj").write_bytes(b"// f1\n")
        (src / "sub_a/f2.cj").write_bytes(b"// f2\n")
        output = self.root / "sdk"
        result = self.run_cli(repo, "--output", str(output))
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = {row["path"] for row in exporter.verify_export(output)["files"]}
        for path in ("framework/src/sub_a/shared_name.cj",
                     "framework/src/sub_b/shared_name.cj",
                     "framework/src/sub_a/f1.cj", "framework/src/sub_a/f2.cj"):
            self.assertIn(path, rows)
        self.assertEqual(sdk_filename_gate_failures(output), [])


class PathTreeCrossConflictTest(unittest.TestCase):
    """Manifests with file/parent/manifest conflicts are refused by both gates."""

    SCENARIOS = (
        ("case-conflicting parents", (
            ("framework/src/SolCase/a.cj", "origin/SolCase/a.cj", b"// upper\n"),
            ("framework/src/solcase/b.cj", "origin/solcase/b.cj", b"// lower\n"))),
        ("file versus parent directory", (
            ("docs/SolNode", "origin/SolNode", b"node\n"),
            ("docs/solnode/nested.md", "origin/solnode/nested.md", b"nested\n"))),
        ("manifest as a parent directory", (
            ("SOURCE-MANIFEST.JSON/extra.md", "origin/extra.md", b"extra\n"),)),
    )

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        sensitive = build_case_sensitive_root(self.root)
        if sensitive != self.root:
            self.addCleanup(subprocess.run, ["hdiutil", "detach", str(sensitive), "-quiet"],
                            capture_output=True)
        self.sensitive = sensitive
        repo = build_minimal_export_repo(sensitive)
        self.baseline = self.root / "baseline-sdk"
        script = repo / exporter.FRAMEWORK / "platforms/windows/scripts/export_windows_sdk.py"
        result = subprocess.run(
            [sys.executable, "-B", str(script), "--source-tree", "--output", str(self.baseline)],
            capture_output=True, text=True, cwd=str(repo))
        self.assertEqual(result.returncode, 0, result.stderr)
        exporter.verify_export(self.baseline)

    @staticmethod
    def add_rows(output, entries):
        """Persist conflicting files on the case-sensitive tree and re-digest."""
        lock = json.loads((output / exporter.MANIFEST).read_bytes())
        for path, origin, data in entries:
            target = output / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            lock["files"].append({"path": path, "bytes": len(data),
                                  "sha256": hashlib.sha256(data).hexdigest(),
                                  "origin": origin})
        redigest(lock)
        (output / exporter.MANIFEST).write_bytes(
            (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode())

    def test_verify_export_and_alignment_gate_both_refuse(self):
        for index, (name, entries) in enumerate(self.SCENARIOS):
            with self.subTest(scenario=name):
                output = self.sensitive / f"scenario-{index}"
                shutil.copytree(self.baseline, output)
                self.add_rows(output, entries)
                with self.assertRaisesRegex(ValueError, "collid"):
                    exporter.verify_export(output)
                failures = sdk_filename_gate_failures(output)
                self.assertTrue(
                    any("three-stage Windows path-tree" in label for label, _ in failures),
                    failures)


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

    def test_all_six_windows_starters_ship(self):
        names = {path.name for path in TEMPLATES.iterdir() if path.is_dir()}
        self.assertEqual(names, {"asset_library", "document_workbench", "mixed_form",
                                 "prototype_host", "ui_only", "workspace_workbench"})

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
