#!/usr/bin/env python3
"""Export the portable CJGUI Windows x64 development-preview SDK.

The package is a controlled-source SDK: it carries the verified common core
sources, the Windows native bridge, the selected Cangjie manifests, the
Windows create/build/run entries, the start templates and the current
`cjgui-app-dev` skill snapshot. It carries no prebuilt object archives, no
build targets and no credentials, so a consumer compiles framework and native
from the same pinned inputs on the target machine.

Selection is a commit plus the narrow shared backports already accepted by the
Windows physical delivery. The exporter records every file's origin and hash in
`source-manifest.json`; the receiver-side builder verifies that manifest and
refuses mixed inputs.
"""

import argparse
import hashlib
import io
import json
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
from pathlib import Path


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[4]
FRAMEWORK = "runtime/cjgui"
LINUX_LIST = f"{FRAMEWORK}/platforms/linux/framework-sources.txt"
SHARED = f"{FRAMEWORK}/shared_operation_core"
NATIVE = f"{FRAMEWORK}/platforms/windows/native"
SKILL = f"{FRAMEWORK}/skills/cjgui-app-dev"
TEMPLATES = f"{FRAMEWORK}/templates/windows_application"
DOCS = f"{FRAMEWORK}/platforms/windows/sdk"
BASE_REVISION = "2258623f6c77b77717afd0ae678cf54b12bc87ff"
APPROVED_SHARED_SOURCE = "work/prototype-public-observation-20261114/rework/sdk-public-r17"
DEFAULT_SDK = "1.1.5"
MANIFEST = "source-manifest.json"
VERSION = "VERSION.json"
PACKAGE = "cjgui-windows-dev-preview"
LINK_FLAGS = ("--gc-sections -ld3d11 -ld3dcompiler -ldxgi -ldxguid -ldwrite -limm32 "
              "-luuid -luser32 -lgdi32 -ladvapi32 -lole32 -lwindowscodecs -lws2_32")
SKIP_DIR_NAMES = {"__pycache__", ".git", "target", ".cjgui"}
SKIP_FILE_SUFFIXES = {".pyc", ".pyo"}
TEMPLATE_FILE_SUFFIXES = (".template", ".cj", ".py", ".md", ".txt", ".json", ".toml", ".cfg",
                          ".png", ".jpg", ".jpeg", ".gif")
TEMPLATE_IMAGE_NAME = re.compile(r"\"([A-Za-z0-9_.-]+\.(?:png|jpe?g|gif))\"")
TEMPLATE_RUNTIME_STATE = frozenset({"session.json"})

# Files that are part of the verified common source but NOT part of the pinned
# common-core commit this exporter froze. They come from the current working
# tree and are only accepted when their sha256 equals the he3-locked verified
# copy (except the two new modules authored for this stage, whose bytes are
# fixed by this exporter and recorded per file in the manifest). This keeps the
# package reproducible and makes "which source is this" checkable instead of
# silently mixing trees.
COMMON_OVERLAYS = (
    ("framework/shared_operation_core/src/shared_operation_contract.cj",
     f"{FRAMEWORK}/shared_operation_core/src/shared_operation_contract.cj",
     "4ef31f6828c8758736f41717ab58514c94e357df9d9f5a31141620c281b5b05b",
     "he3-locked multi-target contract; equal bytes verified"),
    ("framework/shared_operation_core/src/shared_operation_transport.cj",
     "runtime/cjgui/platforms/windows/scripts/frozen-overlays/shared_operation_transport.cj",
     "972ac730cf1b0abfd40b9a9a6018426b36f4e01b560b8c079c4cd7629b698ff5",
     "frozen preview17 verified transport + targeted-only action visibility fix; current main tree diverged, do not mix"),
    ("framework/src/composable_ui_generated_workspace.cj",
     f"{FRAMEWORK}/src/composable_ui_generated_workspace.cj",
     "60e9883f0ac601496e9098eb7115b2b01c2e5db97b20261e6bffeb17ddd6ca76",
     "he3-locked generated workspace catalog; equal bytes verified"),
    ("framework/src/composable_ui_work_session.cj",
     f"{FRAMEWORK}/src/composable_ui_work_session.cj",
     "1875f6c64c0da0bfcf18cb11ca96ba9e29b87e8e5381bf63b16e3d16b354f1e9",
     "he3-locked bounded work-session envelope; equal bytes verified"),
    ("framework/src/composable_ui_view_context.cj",
     f"{FRAMEWORK}/src/composable_ui_view_context.cj",
     "af00a4bccf5aaacbbced81cf61d110a4b3a3383c83bcb457027f5a6438cc9eed",
     "workspace-collaboration per-view context (new common module); 2026-11-29 retire-generation fix"),
    ("framework/src/windows_workspace_host.cj",
     f"{FRAMEWORK}/src/windows_workspace_host.cj",
     "b7271daaf8ab59264187db4a264ebcda081dc5dc9f1d483f5c845e34c648e5b9",
     "workspace-collaboration Windows multi-window host (new common module); 2026-11-29 deferred-reopen fix"),
    ("framework/shared_operation_core/cjgui_generated_client.py",
     f"{SHARED}/cjgui_generated_client.py",
     "f2641413fb8ecb683eec1d86a2844eb1a40076e7ca1c6d18f6261fbdcb65e93e",
     "he3-locked targeted generated-UI public client; equal bytes verified"),
    ("framework/shared_operation_core/cjgui_generated_edit.py",
     f"{SHARED}/cjgui_generated_edit.py",
     "5d2e196e1700cc9269af61c1c2d3b343161caebbf98d154fad6e82b5fae995a4",
     "he3-locked targeted generated-edit public client; equal bytes verified"),
    ("framework/shared_operation_core/cjgui_ui_document.py",
     f"{SHARED}/cjgui_ui_document.py",
     "6d409024e2a3487209e00ce7d87ecbf33978e16249287a6782ff0207c298a4a3",
     "he3-locked UI-document public client; equal bytes verified"),
    ("framework/shared_operation_core/example_generated_edit.py",
     f"{SHARED}/example_generated_edit.py",
     "fe4f97ab7765ddb25e928b8a48c1bc21c430b7a08909710494b40c6771702a0e",
     "he3-locked runtime-edit example; equal bytes verified"),
    ("framework/shared_operation_core/GENERATED_EDITING.md",
     "runtime/cjgui/platforms/windows/scripts/frozen-overlays/GENERATED_EDITING.md",
     "a8ee0ff6ce688535f640dca33470c67cb2a0f9756a0a525aae84018a6a4ac2c9",
     "preview27-approved generated-editing guide, frozen bytes; the main-tree guide changed afterwards and is not re-approved for this package"),
    ("framework/shared_operation_core/DOCUMENT_CLIENT.md",
     f"{SHARED}/DOCUMENT_CLIENT.md",
     "8e11ecde65ac6ca4520db48b647fc96b8950e5654e2d978ad7e2215cdc6df62d",
     "working-tree typed-document client guide"),
)
OVERLAY_FRAMEWORK_FILES = {
    "composable_ui_generated_workspace.cj",
    "composable_ui_work_session.cj",
    "composable_ui_view_context.cj",
    "windows_workspace_host.cj",
}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def git(*args):
    return subprocess.check_output(["git", "-C", str(REPO), *args])


class Source:
    def __init__(self, revision):
        self.commit = git("rev-parse", "--verify", f"{revision or 'HEAD'}^{{commit}}").decode().strip()
        self.frozen = None
        self.reads = {}
        self.live_reads = {}
        if revision:
            # Only inputs that must come from the pinned commit are archived;
            # SDK entries added later are read from the working tree.
            paths = [f"{FRAMEWORK}/src", f"{FRAMEWORK}/cjpm.toml", LINUX_LIST, SHARED, NATIVE,
                     f"{FRAMEWORK}/native/cjgui_internal_renderer.h"]
            data = git("archive", "--format=tar", self.commit, "--", *paths)
            with tarfile.open(fileobj=io.BytesIO(data)) as archive:
                self.frozen = {item.name: archive.extractfile(item).read()
                               for item in archive if item.isfile()}

    def read(self, origin):
        if self.frozen is None:
            path = REPO / origin
            if path.resolve() != path:
                raise ValueError(f"source is a symlink: {origin}")
            data = path.read_bytes()
        else:
            if origin not in self.frozen:
                raise ValueError(f"source is absent from {self.commit}: {origin}")
            data = self.frozen[origin]
        self.reads[origin] = sha256(data)
        return data

    def list(self, root):
        prefix = f"{root}/"
        if self.frozen is None:
            base = REPO / root
            return sorted((p.relative_to(REPO).as_posix() for p in base.rglob("*") if p.is_file()
                           and not (set(p.relative_to(base).parts) & SKIP_DIR_NAMES)
                           and p.suffix not in SKIP_FILE_SUFFIXES))
        return sorted(p for p in self.frozen if p.startswith(prefix) and not p.endswith("/"))

    def package_files(self, root):
        prefix = f"{root}/src/"
        if self.frozen is None:
            paths = (p.relative_to(REPO).as_posix() for p in (REPO / prefix).rglob("*.cj"))
        else:
            paths = (p for p in self.frozen if p.startswith(prefix) and p.endswith(".cj"))
        files = sorted(p for p in paths if not p.endswith("_test.cj"))
        if not files:
            raise ValueError(f"no production sources in {root}")
        return files

    def read_live(self, origin):
        """Read a file from the working tree (SDK entries added after the pin)."""
        path = REPO / origin
        if path.resolve() != path:
            raise ValueError(f"source is a symlink: {origin}")
        data = path.read_bytes()
        self.live_reads[origin] = sha256(data)
        return data

    def list_live(self, root):
        base = REPO / root
        if not base.is_dir():
            return []
        return sorted(p.relative_to(REPO).as_posix() for p in base.rglob("*") if p.is_file()
                      and not (set(p.relative_to(base).parts) & SKIP_DIR_NAMES)
                      and p.suffix not in SKIP_FILE_SUFFIXES)

    def verify_unchanged(self):
        for path, expected in self.live_reads.items():
            if sha256((REPO / path).read_bytes()) != expected:
                raise ValueError(f"source changed while exporting: {path}")
        if self.frozen is None:
            for path, expected in self.reads.items():
                if sha256((REPO / path).read_bytes()) != expected:
                    raise ValueError(f"source changed while exporting: {path}")


class SharedSnapshot:
    """Read-only approved common-source snapshot (Mac r17 delivery).

    The snapshot's own source-manifest is the authority for every selected
    common file. The exporter records the snapshot-relative origin, so a later
    reader can distinguish approved common bytes from Windows platform inputs.
    """

    def __init__(self, root):
        self.root = root
        manifest_path = root / "source-manifest.json"
        if not manifest_path.is_file():
            raise ValueError(f"shared snapshot manifest is missing: {manifest_path}")
        raw = manifest_path.read_bytes()
        manifest = json.loads(raw)
        self.manifest_sha256 = sha256(raw)
        self.entries = {row["path"]: row for row in manifest["files"]}
        self.root_rel = root.relative_to(REPO).as_posix()
        self.reads = {}

    def read(self, relative):
        path = self.root / relative
        if not path.is_file():
            raise ValueError(f"shared snapshot file is missing: {relative}")
        data = path.read_bytes()
        row = self.entries.get(relative)
        if row is None:
            raise ValueError(f"shared snapshot file is not in its manifest: {relative}")
        if row["sha256"] != sha256(data):
            raise ValueError(f"shared snapshot file changed: {relative}")
        self.reads[relative] = sha256(data)
        origin = f"{self.root_rel}/{relative} (approved r17 common source)"
        return data, origin


def manifest_source_list(data):
    names = data.decode().splitlines()
    if len(names) != len(set(names)) or any(
        not name.endswith(".cj") or name.endswith("_test.cj") or Path(name).name != name
        for name in names):
        raise ValueError("expected unique production source basenames in framework source list")
    return names


def template_resource_root(working):
    """Folder of a template that its relative resource paths resolve against."""
    return working.rstrip("/") if working else ""


def verify_template_resource_closure(files):
    """A starter must carry every file its normal launch needs.

    `create_app.ps1` only copies the template. A relative image path in a
    template source resolves against the `workingDirectory` the template's
    manifest declares, so that directory and every referenced image must be in
    the package. Otherwise a normally created project starts without them and
    only a hand-completed project would show the picture.
    """
    templates = {}
    for path, (data, _) in files.items():
        if not path.startswith("templates/"):
            continue
        parts = path.split("/", 2)
        if len(parts) < 3:
            continue  # the templates/README.md entry, not a starter
        templates.setdefault(parts[1], {})[parts[2]] = data
    for name, entries in sorted(templates.items()):
        if "cjgui-app.json.template" not in entries:
            continue
        manifest = json.loads(entries["cjgui-app.json.template"].decode("utf-8-sig"))
        working = manifest.get("workingDirectory") or ""
        if working == "app":
            continue
        root = template_resource_root(working)
        if root and not any(entry.startswith(root + "/") for entry in entries):
            raise ValueError(f"template {name} declares workingDirectory={working!r} but ships no such folder")
        for source_name, data in entries.items():
            if (not source_name.startswith("src/") or not source_name.endswith(".cj") or
                    source_name.endswith("_test.cj")):
                continue
            for image in TEMPLATE_IMAGE_NAME.findall(data.decode("utf-8-sig")):
                resource = f"{root}/{image}" if root else image
                if resource not in entries:
                    raise ValueError(f"template {name} references {image!r} but ships no {resource}")


def framework_manifest(sdk_version):
    return (
        "# Windows x64 configuration for the frozen CJGUI common core.\n"
        "[package]\n"
        f'cjc-version = "{sdk_version}"\n'
        'name = "cjgui"\n'
        'version = "0.0.0"\n'
        'output-type = "static"\n'
        'src-dir = "src"\n'
        'compile-option = "--cfg cjgui_ohos_slider_capture=off"\n'
        "\n"
        "[dependencies]\n"
        'cjgui_shared_operation_core = { path = "./shared_operation_core" }\n'
        "\n"
        "[ffi.c]\n"
        'cjgui_internal_renderer = { path = "./native/lib" }\n'
    ).encode()


def executable_manifest(name, dependencies, sdk_version):
    lines = [
        "# Windows x64 application configuration generated from the SDK manifest.",
        "[package]",
        f'cjc-version = "{sdk_version}"',
        f'name = "{name}"',
        'version = "0.0.0"',
        'output-type = "executable"',
        'src-dir = "src"',
        "",
        "[dependencies]",
    ]
    lines += [f'{dep} = {{ path = "{path}" }}' for dep, path in dependencies.items()]
    lines += ["", "[ffi.c]", 'cjgui_internal_renderer = { path = "./.cjgui/native/lib" }']
    return ("\n".join(lines) + "\n").encode()


def collect(sdk_version, package_version, revision, extra_skill_source=None, shared_source=None):
    source = Source(revision)
    shared = SharedSnapshot(REPO / shared_source) if shared_source else None
    files = {}

    def add(path, origin, data=None):
        if data is None:
            data = source.read(origin)
            for patch in native_backports:
                if patch["origin"] != origin:
                    continue
                before, after = patch["before"].encode(), patch["after"].encode()
                if data.count(before) == 1:
                    data = data.replace(before, after)
                elif data.count(after) != 1:
                    raise ValueError(f"native backport context changed: {origin}")
        files[path] = (data, origin)
        return data

    # common core, selected by the accepted production source list, with the
    # narrow shared backports that the Windows physical delivery already uses.
    backports_path = HERE / "framework-backports.json"
    backports = json.loads(backports_path.read_bytes())
    native_backports_path = HERE / "native-backports.json"
    native_backports = json.loads(native_backports_path.read_bytes())
    shared_core_backports = json.loads((HERE / "shared-core-backports.json").read_bytes())
    extra_path = HERE / "framework-sources-extra.txt"
    extra = extra_path.read_bytes()
    shared_extra_path = HERE / "shared-sources-r17-extra.txt"
    shared_extra = shared_extra_path.read_bytes() if shared is not None else b""
    base = source.read(LINUX_LIST)
    names = sorted(set(manifest_source_list(base) + manifest_source_list(extra) +
                       manifest_source_list(shared_extra)))
    for name in names:
        if shared is not None:
            data, origin = shared.read(f"framework/cjgui/src/{name}")
            if name == "composable_ui_window.cj":
                header = ("    private func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,\n"
                          "        acceptedSourceChoice: Bool): Unit {\n")
                comment = ("        // Generated single-line field edits can arrive with an unavailable\n"
                           "        // selection (-1). The gesture decision speaks in UInt64 native facts;\n"
                           "        // converting a negative selection would overflow before any owner is\n"
                           "        // consulted. Such an event has no source-gesture choice to settle.\n")
                before = (header + comment +
                          "        if (event.selectionStart < 0 || event.selectionEnd < 0) { return }\n").encode()
                after = (header + comment +
                         "        if (event.selectionStart < 0 || event.selectionEnd < 0 ||\n"
                         "            event.resourceId < 0 || event.nodeKind < 0) { return }\n").encode()
                if data.count(before) == 1:
                    data = data.replace(before, after)
                elif data.count(after) != 1:
                    raise ValueError("r17 window guard context changed")
            files[f"framework/src/{name}"] = (data, origin)
            continue
        if name in OVERLAY_FRAMEWORK_FILES:
            # Not part of the pinned commit; applied from the verified overlay
            # table below and recorded with its own origin/hash.
            continue
        origin = f"{FRAMEWORK}/src/{name}"
        data = source.read(origin)
        for patch in backports:
            if patch["origin"] != origin:
                continue
            before, after = patch["before"].encode(), patch["after"].encode()
            if data.count(before) == 1:
                data = data.replace(before, after)
            elif data.count(after) != 1:
                raise ValueError(f"shared backport context changed: {origin}")
        files[f"framework/src/{name}"] = (data, origin)
    add("framework/cjpm.toml", LINUX_LIST, framework_manifest(sdk_version))
    files["framework/framework-sources.txt"] = (
        (base.decode().rstrip("\n") + "\n" + extra.decode().rstrip("\n") + "\n" + shared_extra.decode().rstrip("\n") + "\n").encode(), LINUX_LIST)

    # shared operation core package plus the same-version public clients.
    if shared is not None:
        core_manifest, core_origin = shared.read("framework/cjgui/shared_operation_core/cjpm.toml")
        if tomllib.loads(core_manifest.decode())["package"]["cjc-version"] != "1.1.3":
            raise ValueError("unexpected shared operation core manifest")
        files["framework/shared_operation_core/cjpm.toml"] = (
            core_manifest.replace(b'cjc-version = "1.1.3"', f'cjc-version = "{sdk_version}"'.encode()), core_origin)
        for row in shared.entries:
            if not row.startswith("framework/cjgui/shared_operation_core/src/") or not row.endswith(".cj"):
                continue
            relative = row.removeprefix("framework/cjgui/shared_operation_core/")
            data, origin = shared.read(row)
            for patch in shared_core_backports:
                if patch["file"] != relative:
                    continue
                before, after = patch["before"].encode(), patch["after"].encode()
                if data.count(before) == 1:
                    data = data.replace(before, after)
                elif data.count(after) != 1:
                    raise ValueError(f"shared-core backport context changed: {relative}")
            files[f"framework/shared_operation_core/{relative}"] = (data, origin)
        for name in ("client.py", "cjgui_generated_client.py", "cjgui_generated_edit.py",
                     "cjgui_ui_document.py", "example_generated_edit.py"):
            data, origin = shared.read(f"framework/cjgui/shared_operation_core/{name}")
            files[f"framework/shared_operation_core/{name}"] = (data, origin)
    else:
        for path in source.package_files(SHARED):
            add(f"framework/shared_operation_core/{path.removeprefix(SHARED + '/')}", path)
        core_manifest = source.read(f"{SHARED}/cjpm.toml")
        if tomllib.loads(core_manifest.decode())["package"]["cjc-version"] != "1.1.3":
            raise ValueError("unexpected shared operation core manifest")
        files["framework/shared_operation_core/cjpm.toml"] = (
            core_manifest.replace(b'cjc-version = "1.1.3"', f'cjc-version = "{sdk_version}"'.encode()), f"{SHARED}/cjpm.toml")
        for name in ("client.py", "cjgui_generated_client.py"):
            add(f"framework/shared_operation_core/{name}", f"{SHARED}/{name}")
    # The typed document client is a same-version public entry that the frozen
    # common-core commit predates. It travels as an explicit working-tree
    # overlay; its manifest row records that origin so the package can show
    # which consumer entry is not part of the frozen commit.
    document_client_origin = f"{SHARED}/cjgui_document_client.py"
    if (REPO / document_client_origin).is_file():
        files[f"framework/shared_operation_core/cjgui_document_client.py"] = (
            source.read_live(document_client_origin),
            f"{document_client_origin} (typed document client, working tree overlay)")
    # Approved shared application package used by the migrated mature consumer.
    if shared is not None:
        domain_manifest, domain_origin = shared.read("framework/rule_set_application/cjpm.toml")
        files["framework/rule_set_application/cjpm.toml"] = (
            domain_manifest.replace(b'cjc-version = "1.1.3"', f'cjc-version = "{sdk_version}"'.encode())
            .replace(b'../cjgui/shared_operation_core', b'../shared_operation_core'),
            domain_origin)
        for row in shared.entries:
            if (not row.startswith("framework/rule_set_application/src/") or
                    not row.endswith(".cj") or row.endswith("_test.cj")):
                continue
            relative = row.removeprefix("framework/rule_set_application/")
            data, origin = shared.read(row)
            files[f"framework/rule_set_application/{relative}"] = (data, origin)

    # Verified common overlays for the workspace-collaboration stage. Each row
    # is a file the pinned commit does not carry (or carries an older contract)
    # and the sha256 above is checked before the bytes enter the package.
    for sdk_path, origin, expected_sha, note in COMMON_OVERLAYS:
        if shared is not None and not sdk_path.endswith(("GENERATED_EDITING.md", "DOCUMENT_CLIENT.md")):
            continue
        data = source.read_live(origin)
        if sha256(data) != expected_sha:
            raise ValueError(f"common overlay changed: {origin} sha256={sha256(data)}")
        files[sdk_path] = (data, f"{origin} ({note})")

    # Windows native bridge: exactly the verified bridge units. The adjacent
    # Pharos application support files are a different line and stay out.
    for name in ("cjgui_windows_renderer.c", "cjgui_windows_wic.c",
                 "cjgui_windows_wic.h", "cjgui_windows_platform_answers.c"):
        add(f"native/src/{name}", f"{NATIVE}/{name}")
    system_services = f"{NATIVE}/cjgui_windows_system_services.c"
    files["native/src/cjgui_windows_system_services.c"] = (
        source.read_live(system_services),
        f"{system_services} (Windows platform answer overlay)")
    add("native/include/cjgui_internal_renderer.h", f"{FRAMEWORK}/native/cjgui_internal_renderer.h")

    # Windows create/build/run entries plus the starter templates, the skill
    # snapshot and the package docs are SDK entries added after the pinned
    # common-core commit; they are exported from the current working tree and
    # recorded with their own hashes and origin.
    for name in ("create_app.ps1", "build_app.ps1", "run_app.ps1"):
        origin = f"{FRAMEWORK}/platforms/windows/scripts/{name}"
        files[f"tools/{name}"] = (source.read_live(origin), origin)

    # Starter templates: the placeholder SDK path is resolved by create_app.ps1.
    for origin in source.list_live(TEMPLATES):
        relative = origin.removeprefix(TEMPLATES + "/")
        if Path(relative).name in TEMPLATE_RUNTIME_STATE:
            # A saved work session is runtime state of a previous run, never a
            # starter input: a normally created project must open clean.
            continue
        if relative.endswith(TEMPLATE_FILE_SUFFIXES):
            files[f"templates/{relative}"] = (source.read_live(origin), origin)
    verify_template_resource_closure(files)

    # Full cjgui-app-dev snapshot: scripts, references and assets travel with
    # the package so an external consumer can identify/lookup with this version.
    skill_root = extra_skill_source or SKILL
    for origin in source.list_live(skill_root):
        relative = origin.removeprefix(skill_root + "/")
        files[f"skill/cjgui-app-dev/{relative}"] = (source.read_live(origin), origin)

    # Package documentation.
    for origin in source.list_live(DOCS):
        relative = origin.removeprefix(DOCS + "/")
        files[f"docs/{relative}"] = (source.read_live(origin), origin)

    skill_text = files["skill/cjgui-app-dev/SKILL.md"][0].decode()
    skill_version = next((line.split(":", 1)[1].strip().strip('"')
                          for line in skill_text.splitlines()
                          if "skill-version:" in line), "unknown")
    version = {
        "format": 1,
        "package": PACKAGE,
        "package_version": package_version,
        "profile": "windows-x64-dev-preview",
        "source_commit": source.commit,
        "shared_source": {
            "root": shared.root_rel if shared is not None else "",
            "manifest_sha256": shared.manifest_sha256 if shared is not None else "",
        },
        "shared_source_selected_files": sum(1 for path, (data, origin) in files.items()
                                             if origin and "approved r17 common source" in origin),
        "cangjie_sdk": sdk_version,
        "framework_optimization": 0,
        "framework_build": "windows staged codegen (frontend, opt O0, llc O1), cjpm consumer link",
        "native_bridge": "windows x64 (D3D11 / WIC)",
        "skill_version": skill_version,
        "core_source": f"commit {source.commit}",
        "native_backports_sha256": sha256(native_backports_path.read_bytes()),
        "shared_core_backports_sha256": sha256((HERE / "shared-core-backports.json").read_bytes()),
        "shared_core_backports": [{"file": patch["file"], "reason": patch["reason"]}
                                  for patch in shared_core_backports],
        "shared_public_client": "framework/shared_operation_core/client.py from the approved r17 snapshot; Windows owner/private-DACL descriptor verification retained in that client",
        "shared_public_client_collection_helpers": ["collection_index_declaration", "collection_index_offscreen", "collection_index_unescape", "parse_collection_index", "read_collection_index"],
        "sdk_entry_source": "working tree at export time (tools, templates, skill, docs); recorded per file",
        "template_resources": "each starter ships the workingDirectory folder and every relative image its sources reference; the exporter refuses an incomplete template",
        "templates_runtime_state_excluded": sorted(TEMPLATE_RUNTIME_STATE),
        "document_capability": "shared_operation_core shared_text_document*.cj + framework composable_ui_ui_document*.cj from the pinned common-source commit; typed document client overlay recorded per file",
        "document_client_entry": "templates/document_workbench/client.py (copied by create_app.ps1 into every workbench app; validates the recorded SDK manifest pin and uses the SDK typed client)",
        "workspace_capability": "multi-window Windows host + per-view context + targeted generated-UI provider/transport + bounded work session; common overlays recorded per file",
        "workspace_client_entries": ["framework/shared_operation_core/cjgui_generated_client.py",
                                      "framework/shared_operation_core/cjgui_generated_edit.py",
                                      "framework/shared_operation_core/cjgui_ui_document.py"],
        "window_host": "framework/src/windows_workspace_host.cj (CjguiWindowsWorkspaceHost, experimental)",
        "workspace_v2": "prototype-host template ships the Windows platform branch for declared multi-window workspaces (prototype.json windows[]): shared PrototypeWorkspaceSession/PrototypeWorkspaceMultiHost over CjguiWindowsWorkspaceHost, one single-window host per declared window, public connection started after the windows open; sample project templates/prototype_host/workspace-project; see docs/SUPPORT.md for the verified scope",
        "common_overlay_sha256": {row[1]: row[2] for row in COMMON_OVERLAYS},
        "shared_client_overlays": ["framework/shared_operation_core/cjgui_document_client.py",
                                    "framework/shared_operation_core/cjgui_generated_client.py",
                                    "framework/shared_operation_core/cjgui_generated_edit.py",
                                    "framework/shared_operation_core/cjgui_ui_document.py"],
        "prebuilt_binaries": False,
        "support": "docs/SUPPORT.md",
    }
    files[VERSION] = ((json.dumps(version, indent=2, ensure_ascii=False) + "\n").encode(), "generated")
    for patch in shared_core_backports:
        relative = patch["file"]
        data = files[f"framework/shared_operation_core/{relative}"][0]
        if patch["after"].encode() not in data:
            raise ValueError(f"shared-core backport did not change {relative}")
    applied_native = sorted({patch["origin"] for patch in native_backports})
    for origin in applied_native:
        if origin not in source.reads:
            raise ValueError(f"native backport origin was not exported: {origin}")
        patched = next(data for path, (data, item) in files.items() if item == origin)
        if not any(patch["after"].encode() in patched for patch in native_backports):
            raise ValueError(f"native backport did not change {origin}")
    source.verify_unchanged()
    return files, version


def write_export(files, version, output, replace):
    if output.exists() and not replace:
        raise ValueError(f"output exists; pass --replace to update an intact export: {output}")
    lock_path = output / MANIFEST
    if output.exists():
        if not lock_path.is_file():
            raise ValueError(f"output exists without an owned manifest: {output}")
        expected = {row["path"] for row in json.loads(lock_path.read_bytes())["files"]}
        found = {p.relative_to(output).as_posix() for p in output.rglob("*") if p.is_file()}
        if found != expected | {MANIFEST}:
            raise ValueError(f"output contents were edited; choose a different output path: {output}")
    output.mkdir(parents=True, exist_ok=True)
    written = []
    for path, (data, origin) in sorted(files.items()):
        destination = output / path
        destination.parent.mkdir(parents=True, exist_ok=True)
        if destination.exists() and destination.read_bytes() == data:
            continue
        destination.write_bytes(data)
        written.append(path)
    rows = [{"path": path, "bytes": len(data), "sha256": sha256(data), "origin": origin}
            for path, (data, origin) in sorted(files.items())]
    rows.append({"path": VERSION, "bytes": len(files[VERSION][0]), "sha256": sha256(files[VERSION][0]),
                 "origin": "generated"})
    lock = {
        "format": 1,
        "profile": version["profile"],
        "package": version["package"],
        "package_version": version["package_version"],
        "source_commit": version["source_commit"],
        "cangjie_sdk": version["cangjie_sdk"],
        "skill_version": version["skill_version"],
        "files": sorted({row["path"]: row for row in rows}.values(), key=lambda row: row["path"]),
    }
    lock["exported_content_sha256"] = sha256(
        "\n".join(f'{row["path"]} {row["sha256"]}' for row in lock["files"]).encode())
    lock["source_content_sha256"] = sha256(
        "\n".join(f'{row["origin"]} {row["sha256"]}' for row in lock["files"]).encode())
    lock_bytes = (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode()
    lock_path.write_bytes(lock_bytes)
    # Remove files that are no longer part of this export.
    expected = {row["path"] for row in lock["files"]}
    for path in sorted(output.rglob("*"), reverse=True):
        if path.is_file() and path.relative_to(output).as_posix() not in expected | {MANIFEST}:
            path.unlink()
    return {"source": str(output), "manifest_sha256": sha256(lock_bytes),
            "written": len(written) + (0 if lock_path.stat().st_size == len(lock_bytes) else 0),
            "files": len(lock["files"]), "package_version": version["package_version"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--package-version", default="20261112.preview1")
    parser.add_argument("--sdk-version", default=DEFAULT_SDK, choices=("1.1.3", "1.1.5"))
    parser.add_argument("--source-revision", default=BASE_REVISION)
    parser.add_argument("--source-tree", action="store_true",
                        help="export the working tree instead of a commit (local experiments only)")
    parser.add_argument("--replace", action="store_true")
    parser.add_argument("--skill-source", help="alternative cjgui-app-dev source root (repo-relative)")
    parser.add_argument("--shared-source", default=APPROVED_SHARED_SOURCE, help="approved common-source snapshot root (repo-relative)")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    revision = None if args.source_tree else args.source_revision
    files, version = collect(args.sdk_version, args.package_version, revision, args.skill_source,
                              args.shared_source)
    if args.dry_run:
        print(json.dumps(version, indent=2, ensure_ascii=False))
        return 0
    result = write_export(files, version, args.output.resolve(), args.replace)
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
