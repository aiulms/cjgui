#!/usr/bin/env python3
"""Checks for the Windows SDK exporter.

Run: python3 -B runtime/cjgui/platforms/windows/scripts/test_export_windows_sdk.py
"""

import contextlib
import hashlib
import io
import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import export_windows_sdk as exporter  # noqa: E402

REPO = HERE.parents[4]
TEMPLATES = REPO / "runtime/cjgui/templates/windows_application"
NATIVE_BACKPORTS = json.loads((HERE / "native-backports.json").read_bytes())
PINNED = exporter.BASE_REVISION

WIC_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_wic.c"
WIC_HEADER_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_wic.h"
ANSWERS_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_platform_answers.c"
PUBLIC_HEADER_ORIGIN = f"{exporter.FRAMEWORK}/native/cjgui_internal_renderer.h"
SYSTEM_SERVICES_ORIGIN = f"{exporter.NATIVE}/cjgui_windows_system_services.c"

# Sha256 of the pinned WIC unit and public header after the remaining accepted
# backports; these are the audited baseline bytes the SDK must keep exporting.
PINNED_EXPORT_SHA256 = {
    WIC_ORIGIN: "3d2a81506376e43f63be1783b14724f92197352463266a8425de3704b66ce804",
    PUBLIC_HEADER_ORIGIN: "c3d549b5a31191f4e62c6fad71be55c90f77cf078e778943a277031634e2c21d",
}


def pinned(origin):
    return exporter.git("show", f"{PINNED}:{origin}")


def synthetic_pinned(origin):
    """Pinned-shaped bytes carrying every accepted before-context of origin."""
    contexts = [patch["before"].encode() for patch in NATIVE_BACKPORTS
                if patch["origin"] == origin]
    return b"/* pinned head */\n" + b"\n".join(contexts) + b"\n/* pinned tail */\n"


class FakeSource:
    """Minimal Source stand-in that keeps pinned and live reads separate."""

    def __init__(self, pinned_files, live_files):
        self.pinned_files = pinned_files
        self.live_files = live_files
        self.reads = {}
        self.live_reads = {}

    def read(self, origin):
        data = self.pinned_files[origin]
        self.reads[origin] = hashlib.sha256(data).hexdigest()
        return data

    def read_live(self, origin):
        data = self.live_files[origin]
        self.live_reads[origin] = hashlib.sha256(data).hexdigest()
        return data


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
        self.assertEqual(len(units), 15)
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


class NativeBridgeCollectionTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.native = Path(self.tmp.name)
        self.live_data = {}
        for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER):
            data = f"/* live {name} */\n".encode()
            (self.native / name).write_bytes(data)
            self.live_data[f"{exporter.NATIVE}/{name}"] = data
        self.live_data[SYSTEM_SERVICES_ORIGIN] = b"/* live system services */\n"
        (self.native / "cjgui_windows_system_services.c").write_bytes(
            self.live_data[SYSTEM_SERVICES_ORIGIN])
        self.pin_data = {
            WIC_ORIGIN: synthetic_pinned(WIC_ORIGIN),
            WIC_HEADER_ORIGIN: b"/* pinned wic header */\n",
            ANSWERS_ORIGIN: b"/* pinned platform answers */\n",
            PUBLIC_HEADER_ORIGIN: synthetic_pinned(PUBLIC_HEADER_ORIGIN),
        }

    def collect(self):
        source = FakeSource(self.pin_data, self.live_data)
        return source, exporter.collect_native_bridge(
            source, NATIVE_BACKPORTS, self.native)

    def test_complete_native_closure_paths_and_origins(self):
        source, files = self.collect()
        live_names = (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER,
                      "cjgui_windows_system_services.c")
        expected = {f"native/src/{name}" for name in live_names}
        expected |= {"native/src/cjgui_windows_wic.c", "native/src/cjgui_windows_wic.h",
                     "native/src/cjgui_windows_platform_answers.c",
                     "native/include/cjgui_internal_renderer.h"}
        self.assertEqual(set(files), expected)
        self.assertEqual(sum(1 for path in files
                             if path.startswith("native/src/") and path.endswith(".c")), 18)
        self.assertEqual(sum(1 for path in files
                             if path.startswith("native/src/") and path.endswith(".h")), 2)

        for name in (*exporter.RENDERER_UNITS, exporter.RENDERER_PRIVATE_HEADER):
            origin = f"{exporter.NATIVE}/{name}"
            self.assertEqual(files[f"native/src/{name}"], (self.live_data[origin], origin))
        self.assertEqual(files["native/src/cjgui_windows_system_services.c"][0],
                         self.live_data[SYSTEM_SERVICES_ORIGIN])

        # The three siblings and the public header still come from the pin;
        # the renderer units, private header and system services are live.
        self.assertEqual(set(source.reads),
                         {WIC_ORIGIN, WIC_HEADER_ORIGIN, ANSWERS_ORIGIN, PUBLIC_HEADER_ORIGIN})
        self.assertEqual(set(source.live_reads),
                         {f"{exporter.NATIVE}/{name}" for name in live_names
                          if name != "cjgui_windows_system_services.c"} | {SYSTEM_SERVICES_ORIGIN})
        for path in ("native/src/cjgui_windows_wic.c", "native/src/cjgui_windows_wic.h",
                     "native/src/cjgui_windows_platform_answers.c"):
            self.assertEqual(files[path][1], f"{exporter.NATIVE}/{path.split('/', 2)[2]}")
        self.assertEqual(files["native/include/cjgui_internal_renderer.h"][1],
                         PUBLIC_HEADER_ORIGIN)

    def test_local_headers_and_public_header_locations(self):
        _, files = self.collect()
        self.assertIn("native/src/cjgui_windows_wic.h", files)
        self.assertIn("native/src/cjgui_windows_renderer_internal.h", files)
        self.assertIn("native/include/cjgui_internal_renderer.h", files)
        self.assertNotIn("native/src/cjgui_internal_renderer.h", files)
        self.assertNotIn("native/include/cjgui_windows_renderer_internal.h", files)

    def test_test_hooks_and_support_files_are_not_exported(self):
        _, files = self.collect()
        for path in files:
            lowered = path.lower()
            for fragment in ("pharos_windows_app_support", "posix_compat", "tests/",
                             "fixture", "hook"):
                self.assertNotIn(fragment, lowered, path)
            self.assertFalse(path.endswith((".o", ".a")), path)

    def test_remaining_patches_apply_to_their_own_origin(self):
        _, files = self.collect()
        wic = files["native/src/cjgui_windows_wic.c"][0]
        header = files["native/include/cjgui_internal_renderer.h"][0]
        for patch in NATIVE_BACKPORTS:
            data = wic if patch["origin"] == WIC_ORIGIN else header
            self.assertIn(patch["after"].encode(), data, patch["origin"])

    def test_same_inputs_produce_stable_files(self):
        _, first = self.collect()
        _, second = self.collect()
        self.assertEqual(first, second)

    def test_already_patched_wic_input_is_exported_unchanged(self):
        patched = exporter.apply_native_backports(pinned(WIC_ORIGIN), WIC_ORIGIN,
                                                  NATIVE_BACKPORTS)
        self.pin_data[WIC_ORIGIN] = patched
        _, files = self.collect()
        wic = files["native/src/cjgui_windows_wic.c"][0]
        self.assertEqual(wic, patched)
        self.assertEqual(len(wic), 6558)
        self.assertEqual(wic.count(b"static uint32_t read_be16("), 1)
        self.assertEqual(wic.count(b"static int has_jpeg_sof("), 1)
        self.assertEqual(wic.count(b"static int detect_image_dimensions("), 1)


class NativeBackportsTest(unittest.TestCase):
    def test_exactly_the_three_accepted_backports_remain(self):
        self.assertEqual(len(NATIVE_BACKPORTS), 3)
        self.assertEqual([patch["origin"] for patch in NATIVE_BACKPORTS],
                         [WIC_ORIGIN, WIC_ORIGIN, PUBLIC_HEADER_ORIGIN])
        self.assertFalse(any(patch["origin"].endswith("/" + exporter.LEGACY_RENDERER)
                             for patch in NATIVE_BACKPORTS))

    def test_pinned_exports_keep_their_audited_bytes(self):
        for origin, digest in PINNED_EXPORT_SHA256.items():
            data = exporter.apply_native_backports(pinned(origin), origin, NATIVE_BACKPORTS)
            self.assertEqual(hashlib.sha256(data).hexdigest(), digest, origin)

    def test_after_anchors_are_not_searched_across_origins(self):
        foreign = NATIVE_BACKPORTS[0]["after"].encode()
        with self.assertRaisesRegex(ValueError, "native backport context changed"):
            exporter.apply_native_backports(b"/* unrelated */\n" + foreign,
                                            PUBLIC_HEADER_ORIGIN, NATIVE_BACKPORTS)

    def test_ordered_overwrite_within_one_origin_is_accepted(self):
        patches = [
            {"origin": "unit.c", "before": "alpha", "after": "beta"},
            {"origin": "unit.c", "before": "beta", "after": "gamma"},
        ]
        self.assertEqual(exporter.apply_native_backports(b"alpha", "unit.c", patches),
                         b"gamma")

    def test_already_patched_wic_is_not_patched_twice(self):
        once = exporter.apply_native_backports(pinned(WIC_ORIGIN), WIC_ORIGIN,
                                               NATIVE_BACKPORTS)
        self.assertEqual(len(once), 6558)
        self.assertEqual(hashlib.sha256(once).hexdigest(),
                         PINNED_EXPORT_SHA256[WIC_ORIGIN])
        twice = exporter.apply_native_backports(once, WIC_ORIGIN, NATIVE_BACKPORTS)
        self.assertEqual(twice, once)
        self.assertEqual(twice.count(b"static uint32_t read_be16("), 1)
        self.assertEqual(twice.count(b"static int has_jpeg_sof("), 1)
        self.assertEqual(twice.count(b"static int detect_image_dimensions("), 1)
        self.assertEqual(twice.count(b"if (!detect_image_dimensions(png_bytes"), 1)

    def test_live_after_state_wic_exports_the_audited_bytes(self):
        # HEAD and --source-tree both read this already-patched live unit; the
        # patch #17 `after` text contains its own `before` context.
        live = (REPO / WIC_ORIGIN).read_bytes()
        exported = exporter.apply_native_backports(live, WIC_ORIGIN, NATIVE_BACKPORTS)
        self.assertEqual(exported, live)
        self.assertEqual(len(exported), 6558)
        self.assertEqual(hashlib.sha256(exported).hexdigest(),
                         PINNED_EXPORT_SHA256[WIC_ORIGIN])

    def test_nested_after_context_is_applied_once_or_refused(self):
        patches = [{"origin": "unit.c", "before": "alpha", "after": "alpha beta"}]
        self.assertEqual(exporter.apply_native_backports(b"alpha", "unit.c", patches),
                         b"alpha beta")
        self.assertEqual(exporter.apply_native_backports(b"alpha beta", "unit.c", patches),
                         b"alpha beta")
        with self.assertRaisesRegex(ValueError, "already applied more than once"):
            exporter.apply_native_backports(b"alpha beta alpha beta", "unit.c", patches)


class RendererSourceRecordTest(unittest.TestCase):
    def test_version_record_shape(self):
        record = exporter.renderer_source_record()
        self.assertEqual(record["mode"], "working_tree_overlay")
        self.assertEqual(record["layout"], "split_v1")
        self.assertEqual(record["units"], sorted(exporter.RENDERER_UNITS))
        self.assertEqual(len(record["units"]), 15)
        self.assertTrue(all(name.endswith(".c") for name in record["units"]))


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
