#!/usr/bin/env python3
"""Export the portable CJGUI Windows x64 development-preview SDK.

The package is a controlled-source SDK: it carries the verified common core
sources, the Windows native bridge, the selected Cangjie manifests, the
Windows create/build/run entries, the start templates and the current
`cjgui-app-dev` skill snapshot. It carries no prebuilt object archives, no
build targets and no credentials, so a consumer compiles framework and native
from the same pinned inputs on the target machine.

Selection is one Git revision (the repository HEAD by default, or a full
commit SHA for a release). The common framework, the shared-operation core and
its Python clients, the rule-set application and the 22-file split native
bridge are all read from that same revision. Framework sources are selected
recursively from `runtime/cjgui/src` (production `.cj` only, subdirectories
preserved), and `framework/framework-sources.txt` is generated from the files
actually exported. The live native tree remains the split_v1 whitelist
authority; when exporting from a commit, every selected live native byte must
equal the commit's byte. The exporter records every file's origin and hash in
`source-manifest.json`; the receiver-side builder verifies that manifest and
refuses mixed inputs.
"""

import argparse
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import uuid
from pathlib import Path, PurePosixPath


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[4]
FRAMEWORK = "runtime/cjgui"
SHARED = f"{FRAMEWORK}/shared_operation_core"
RULE_SET = f"{FRAMEWORK}/examples/rule_set_application"
NATIVE = f"{FRAMEWORK}/platforms/windows/native"
SKILL = f"{FRAMEWORK}/skills/cjgui-app-dev"
TEMPLATES = f"{FRAMEWORK}/templates/windows_application"
DOCS = f"{FRAMEWORK}/platforms/windows/sdk"
DEFAULT_SOURCE_REVISION = "HEAD"

# Same-revision public entries of the shared-operation core package: the
# primary client, the four generated/documented clients called out by the
# Windows delivery and the package guides. The production `.cj` sources are
# selected recursively by `Source.package_files`.
SHARED_PUBLIC_FILES = (
    "client.py",
    "cjgui_document_client.py",
    "cjgui_generated_client.py",
    "cjgui_generated_edit.py",
    "cjgui_ui_document.py",
    "example_generated_edit.py",
    "README.md",
    "DOCUMENT_CLIENT.md",
    "GENERATED_EDITING.md",
)

# The accepted Wave 2/5 renderer split: exactly these sixteen translation units
# plus one private header form the split_v1 whitelist. The closure is
# all-or-nothing: a stale monolith, a missing unit/header or any unregistered
# renderer-prefixed file refuses the export. The private header travels in
# `native/src/` beside the units, never in the public `native/include/`.
# `cjgui_windows_posix_compat.c`, `pharos_windows_app_support.c` and their
# private `pharos_windows_abi.h` belong to the Pharos application line and are
# never part of this development-preview SDK closure.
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
    "cjgui_windows_renderer_scroll_bands.c",
    "cjgui_windows_renderer_textraster.c",
)
RENDERER_PRIVATE_HEADER = "cjgui_windows_renderer_internal.h"
LEGACY_RENDERER = "cjgui_windows_renderer.c"
RENDERER_LIVE_NAMES = frozenset((*RENDERER_UNITS, RENDERER_PRIVATE_HEADER))
DEFAULT_SDK = "1.1.5"
# Windows Cangjie 1.1.5 (`cjc.exe` / `cjc-frontend.exe`) cannot open a single
# `.cj` source file whose *name* exceeds 206 characters (207 fails with
# "No such file or directory", independent of the total path length). The
# export keeps every Cangjie name far below that limit and every other member
# below a hard cap, leaving MAX_PATH headroom for an ordinary Windows working
# directory.
MAX_EXPORT_CJ_FILENAME = 140
MAX_EXPORT_FILENAME = 180
MANIFEST = "source-manifest.json"
VERSION = "VERSION.json"
MANIFEST_FIELDS = ("format", "profile", "package", "package_version", "source_commit",
                   "cangjie_sdk", "skill_version", "files")
MANIFEST_DIGESTS = ("exported_content_sha256", "source_content_sha256")
SHA256_HEX = re.compile(r"[0-9a-f]{64}")
# `build_app.ps1` `Assert-Sdk` accepts exactly this character set in a manifest
# path; anything else (spaces, non-ASCII, control characters) is refused by the
# Windows receiver before it extracts or builds.
EXPORT_PATH_CHARS = re.compile(r"[A-Za-z0-9_./-]+")
WINDOWS_RESERVED_DEVICE_NAMES = frozenset(
    {"CON", "PRN", "AUX", "NUL", *(f"COM{i}" for i in range(1, 10)),
     *(f"LPT{i}" for i in range(1, 10))})
FILE_ATTRIBUTE_REPARSE_POINT = 0x400
PACKAGE = "cjgui-windows-dev-preview"
LINK_FLAGS = ("--gc-sections -ld3d11 -ld3dcompiler -ldxgi -ldxguid -ldwrite -limm32 "
              "-luuid -luser32 -lgdi32 -ladvapi32 -lole32 -lwindowscodecs -lws2_32")
SKIP_DIR_NAMES = {"__pycache__", ".git", "target", ".cjgui"}
SKIP_FILE_SUFFIXES = {".pyc", ".pyo"}
TEMPLATE_FILE_SUFFIXES = (".template", ".cj", ".py", ".md", ".txt", ".json", ".toml", ".cfg",
                          ".png", ".jpg", ".jpeg", ".gif")
TEMPLATE_IMAGE_NAME = re.compile(r"\"([A-Za-z0-9_.-]+\.(?:png|jpe?g|gif))\"")
TEMPLATE_RUNTIME_STATE = frozenset({"session.json"})

def sha256(data):
    return hashlib.sha256(data).hexdigest()


def export_cj_relative(origin, relative):
    """Return the exported relative path for one production `.cj` source.

    A name over `MAX_EXPORT_CJ_FILENAME` characters becomes the first 123 stem
    characters plus `__<12 hex of the origin's sha256>.cj`, so the result is
    exactly `MAX_EXPORT_CJ_FILENAME` characters and still ends in `.cj`. The
    digest is taken from the repository origin, not the exported name, so two
    sources sharing a 123-character prefix cannot collide. The subdirectory is
    preserved; the caller keeps the original `origin` in the manifest.
    """
    path = PurePosixPath(relative)
    name = path.name
    if not name.endswith(".cj"):
        raise ValueError(f"not a Cangjie source: {relative}")
    if len(name) <= MAX_EXPORT_CJ_FILENAME:
        return relative
    digest = hashlib.sha256(origin.encode("utf-8")).hexdigest()[:12]
    suffix = f"__{digest}.cj"
    prefix_len = MAX_EXPORT_CJ_FILENAME - len(suffix)
    short_name = f"{name[:-3][:prefix_len]}{suffix}"
    if path.parent != PurePosixPath("."):
        return (path.parent / short_name).as_posix()
    return short_name


def _export_collision(path, origin, previous, parent=None):
    """Error text naming both conflicting origins and target paths."""
    prior_path, prior_origin = previous
    where = f"has parent {parent!r} conflicting with" if parent else "conflicts with"
    return (f"exported paths collide ignoring case: {path!r} (origin {origin!r}) "
            f"{where} {prior_path!r} (origin {prior_origin!r})")


def _add_export_file(files, path, data, origin):
    """Record one export member, naming both origins on an exact destination hit."""
    if path in files:
        raise ValueError(_export_collision(path, origin, (path, files[path][1])))
    files[path] = (data, origin)


def _windows_normalized_path(path):
    """Apply the Win32 rule that trims trailing dots and spaces per segment."""
    return "/".join(part.rstrip(". ") for part in path.split("/"))


def _path_fold_keys(path):
    """Independent dedup keys: raw and Windows-normalized, each lower/casefold.

    The maps stay separate on purpose. A tuple key would require both forms to
    agree; `sol_ς.cj` and `sol_σ.cj` agree only on `casefold()`, while
    `sol_alias.md` and `sol_alias.md.` agree only after tail-trimming.
    """
    normalized = _windows_normalized_path(path)
    return (path.lower(), path.casefold(), normalized.lower(), normalized.casefold())


def _verify_export_path_tree(entries, *, manifest_mode=False):
    """Refuse duplicate, aliased or Win32-invalid paths in three passes.

    The Windows receiver (`build_app.ps1` `Assert-Sdk`) compares complete
    relative paths with `[StringComparer]::OrdinalIgnoreCase`, and a normal
    Win32 path also trims trailing dots and spaces from every segment, so two
    entries such as `sol_ς.cj`/`sol_σ.cj` or `sol_alias.md`/`sol_alias.md.`
    address one file. Four independent maps (raw and Windows-normalized, each
    lower and casefold) cover original names and names shortened by
    `export_cj_relative`.

    Pass 1 compares every file with `source-manifest.json` and with every other
    file. Pass 2 compares every strict ancestor directory with every file and
    with every other directory, so `SolCase/a.cj`/`solcase/b.cj` collide on
    their parents, `A/b/x.cj`/`a/b/y.cj` collide on the shallow `A`/`a`, and
    `docs/SolNode`/`docs/solnode/nested.md` collide across the file/directory
    boundary. Pass 3 applies the receiver's single-path character,
    trailing-dot/space and reserved-device-name rules. `_verify_unique_export_paths`
    and `verify_export` share this one implementation.
    """
    entries = list(entries)
    for path, origin in entries:
        if (not isinstance(path, str) or not path or "\\" in path
                or path.startswith("/") or path.endswith("/") or "//" in path
                or any(part in ("", ".", "..") for part in path.split("/"))):
            if manifest_mode:
                raise ValueError(f"output manifest carries an invalid path: {path!r}")
            raise ValueError(
                f"exported path is not a valid Windows path: {path!r} (origin {origin!r})")
    # `None` marks the reserved manifest entry; real files store (path, origin).
    file_tables = tuple({key: None} for key in _path_fold_keys(MANIFEST))
    for path, origin in entries:
        keys = _path_fold_keys(path)
        for table, key in zip(file_tables, keys):
            if key in table:
                previous = table[key]
                if previous is None:
                    if manifest_mode:
                        raise ValueError(f"output manifest lists itself: {path}")
                    raise ValueError(
                        f"exported path collides with {MANIFEST}: {path!r} "
                        f"(origin {origin!r})")
                if manifest_mode:
                    raise ValueError(
                        f"output manifest repeats a path ignoring case: {path!r} "
                        f"conflicts with {previous[0]!r}")
                raise ValueError(_export_collision(path, origin, previous))
        for table, key in zip(file_tables, keys):
            table[key] = (path, origin)
    dir_tables = ({}, {}, {}, {})
    for path, origin in entries:
        parent = PurePosixPath(path).parent
        while parent != PurePosixPath("."):
            parent_path = parent.as_posix()
            pkeys = _path_fold_keys(parent_path)
            for table, key in zip(file_tables, pkeys):
                if key not in table:
                    continue
                previous = table[key]
                if previous is None:
                    detail = (f"output manifest parent collides with {MANIFEST}: "
                              f"parent {parent_path!r} of {path!r}")
                    if not manifest_mode:
                        detail += f" (origin {origin!r})"
                    raise ValueError(detail)
                if manifest_mode:
                    raise ValueError(
                        f"output manifest path collides ignoring case: {path!r} has "
                        f"parent {parent_path!r} conflicting with {previous[0]!r}")
                raise ValueError(_export_collision(path, origin, previous, parent_path))
            for table, key in zip(dir_tables, pkeys):
                prior = table.get(key)
                if prior is not None and prior[0] != parent_path:
                    prior_dir, prior_file, prior_origin = prior
                    if manifest_mode:
                        raise ValueError(
                            f"output manifest directories collide ignoring case: "
                            f"{path!r} (parent {parent_path!r}) conflicts with "
                            f"{prior_file!r} (parent {prior_dir!r})")
                    raise ValueError(
                        f"exported paths collide ignoring case: {path!r} (origin "
                        f"{origin!r}) has parent {parent_path!r} conflicting with parent "
                        f"{prior_dir!r} of {prior_file!r} (origin {prior_origin!r})")
            for table, key in zip(dir_tables, pkeys):
                table.setdefault(key, (parent_path, path, origin))
            parent = parent.parent
    for path, origin in entries:
        if not _valid_export_path(path):
            if manifest_mode:
                raise ValueError(f"output manifest carries an invalid path: {path!r}")
            raise ValueError(
                f"exported path is not a valid Windows path: {path!r} (origin {origin!r})")


def _verify_unique_export_paths(files):
    """Refuse export files that repeat ignoring case or Windows aliases.

    Every collision names both origins and the target path; only after the
    collision tables are complete is each single path checked against the
    receiver's character, trailing-dot/space and reserved-device-name rules.
    """
    _verify_export_path_tree((path, origin) for path, (_, origin) in files.items())


def git(*args):
    return subprocess.check_output(["git", "-C", str(REPO), *args])


class Source:
    def __init__(self, revision):
        self.commit = git("rev-parse", "--verify", f"{revision or 'HEAD'}^{{commit}}").decode().strip()
        self.mode = "git_revision" if revision else "working_tree"
        self.frozen = None
        self.reads = {}
        self.live_reads = {}
        if revision:
            # The same-revision input set: the recursive framework sources,
            # the shared-operation core (sources, clients and guides), the
            # rule-set application used by asset-library, and the complete
            # native closure. SDK entries added later (tools, templates,
            # skill, docs) are read from the working tree.
            paths = [f"{FRAMEWORK}/src", f"{FRAMEWORK}/cjpm.toml", SHARED, RULE_SET, NATIVE,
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
        """Read a working-tree file (SDK entries and the native live check)."""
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


def renderer_live_closure(native_dir):
    """Validate the live split-renderer closure and return its members.

    The split is all-or-nothing: the legacy monolith, a missing unit or private
    header, or an unregistered `cjgui_windows_renderer_*` file all refuse the
    export. The check runs against the actual live directory, so it starts
    enforcing as soon as the monolith leaves the production tree.
    """
    native_dir = Path(native_dir)
    if not native_dir.is_dir():
        raise ValueError(f"live native directory is missing: {native_dir}")
    monolith = native_dir / LEGACY_RENDERER
    if monolith.exists():
        raise ValueError(f"legacy renderer monolith is still in the live tree: {monolith}")
    found = {path.name: path for path in native_dir.iterdir()
             if path.name.startswith("cjgui_windows_renderer")}
    missing = sorted(name for name in RENDERER_LIVE_NAMES
                     if name not in found or not found[name].is_file())
    if missing:
        raise ValueError("renderer split closure is incomplete: missing " + ", ".join(missing))
    extra = sorted(set(found) - RENDERER_LIVE_NAMES)
    if extra:
        raise ValueError("unregistered renderer sources in the live tree: " + ", ".join(extra))
    return RENDERER_UNITS, RENDERER_PRIVATE_HEADER


def renderer_source_record(mode):
    """VERSION record identifying the split renderer and its source mode."""
    return {
        "mode": mode,
        "layout": "split_v1",
        "units": sorted(RENDERER_UNITS),
    }


NATIVE_SIBLING_FILES = (
    "cjgui_windows_wic.c",
    "cjgui_windows_wic.h",
    "cjgui_windows_platform_answers.c",
    "cjgui_windows_system_services.c",
)


def collect_native_bridge(source, native_dir):
    """Collect the 22-file split_v1 native closure from the same revision.

    The live tree remains the whitelist authority: the legacy monolith, a
    missing unit or private header and any unregistered renderer-prefixed file
    refuse the export. The closure itself is read from the selected revision;
    in `git_revision` mode every selected live byte must equal the revision's
    byte, so a dirty native tree can never be exported under a commit identity.
    `--source-tree` reads the same working tree it validates.
    """
    files = {}
    units, private_header = renderer_live_closure(native_dir)
    for name in (*units, private_header, *NATIVE_SIBLING_FILES):
        origin = f"{NATIVE}/{name}"
        data = source.read(origin)
        live = source.read_live(origin)
        if source.frozen is not None and data != live:
            raise ValueError(f"live native source differs from the exported revision: {origin}")
        files[f"native/src/{name}"] = (data, origin)
    public_header = f"{FRAMEWORK}/native/cjgui_internal_renderer.h"
    data = source.read(public_header)
    live = source.read_live(public_header)
    if source.frozen is not None and data != live:
        raise ValueError(f"live native source differs from the exported revision: {public_header}")
    files["native/include/cjgui_internal_renderer.h"] = (data, public_header)
    return files


def collect(sdk_version, package_version, revision, extra_skill_source=None):
    source = Source(revision)
    files = {}

    # Common framework: every production `.cj` under `src/`, recursively,
    # preserving the source subdirectory layout. The retired 138-name list and
    # its supplement files are no longer read; this is exactly the set the
    # revision's own `cjpm` build compiles. `framework-sources.txt` is derived
    # from the files actually exported.
    framework_sources = source.package_files(FRAMEWORK)
    framework_names = []
    shortened_count = 0
    for origin in framework_sources:
        relative = origin.removeprefix(f"{FRAMEWORK}/src/")
        if relative == origin:
            raise ValueError(f"unexpected framework source path: {origin}")
        exported = export_cj_relative(origin, relative)
        if exported != relative:
            shortened_count += 1
        dest = f"framework/src/{exported}"
        _add_export_file(files, dest, source.read(origin), origin)
        framework_names.append(exported)
    _add_export_file(
        files, "framework/framework-sources.txt",
        ("\n".join(sorted(framework_names)) + "\n").encode(),
        "generated from the exported framework production sources")
    _add_export_file(files, "framework/cjpm.toml", framework_manifest(sdk_version), "generated")

    # Shared operation core package plus its same-revision public entries.
    for origin in source.package_files(SHARED):
        relative = origin.removeprefix(SHARED + "/")
        exported = export_cj_relative(origin, relative)
        dest = f"framework/shared_operation_core/{exported}"
        _add_export_file(files, dest, source.read(origin), origin)
    core_manifest = source.read(f"{SHARED}/cjpm.toml")
    if tomllib.loads(core_manifest.decode())["package"]["cjc-version"] != "1.1.3":
        raise ValueError("unexpected shared operation core manifest")
    _add_export_file(
        files, "framework/shared_operation_core/cjpm.toml",
        core_manifest.replace(b'cjc-version = "1.1.3"', f'cjc-version = "{sdk_version}"'.encode()),
        f"{SHARED}/cjpm.toml")
    for name in SHARED_PUBLIC_FILES:
        origin = f"{SHARED}/{name}"
        _add_export_file(files, f"framework/shared_operation_core/{name}",
                         source.read(origin), origin)

    # Rule-set application package used by the asset-library starter. Its
    # in-tree relative dependency has to become the SDK sibling layout.
    for origin in source.package_files(RULE_SET):
        relative = origin.removeprefix(RULE_SET + "/")
        exported = export_cj_relative(origin, relative)
        dest = f"framework/rule_set_application/{exported}"
        _add_export_file(files, dest, source.read(origin), origin)
    domain_manifest = source.read(f"{RULE_SET}/cjpm.toml")
    if tomllib.loads(domain_manifest.decode())["package"]["cjc-version"] != "1.1.3":
        raise ValueError("unexpected rule set application manifest")
    domain_bytes = (domain_manifest
                    .replace(b'cjc-version = "1.1.3"', f'cjc-version = "{sdk_version}"'.encode())
                    .replace(b'"../../shared_operation_core"', b'"../shared_operation_core"'))
    if b'../../shared_operation_core' in domain_bytes:
        raise ValueError("rule set application dependency path was not rewritten")
    _add_export_file(files, "framework/rule_set_application/cjpm.toml", domain_bytes,
                     f"{RULE_SET}/cjpm.toml")

    # Windows native bridge: the 22-file split_v1 closure read from the same
    # revision, with the live whitelist and (in git_revision mode) byte
    # identity against the live tree. The adjacent Pharos application support
    # files (posix shim, app support, pharos_windows_abi.h) are a different
    # line and stay out.
    for dest, (data, origin) in collect_native_bridge(source, REPO / NATIVE).items():
        _add_export_file(files, dest, data, origin)

    # Windows create/build/run entries plus the starter templates, the skill
    # snapshot and the package docs are SDK entries that live outside the
    # common-source revision; they are exported from the current working tree
    # and recorded with their own hashes and origin.
    for name in ("create_app.ps1", "build_app.ps1", "run_app.ps1"):
        origin = f"{FRAMEWORK}/platforms/windows/scripts/{name}"
        _add_export_file(files, f"tools/{name}", source.read_live(origin), origin)

    # Starter templates: the placeholder SDK path is resolved by create_app.ps1.
    for origin in source.list_live(TEMPLATES):
        relative = origin.removeprefix(TEMPLATES + "/")
        if Path(relative).name in TEMPLATE_RUNTIME_STATE:
            # A saved work session is runtime state of a previous run, never a
            # starter input: a normally created project must open clean.
            continue
        if relative.endswith(TEMPLATE_FILE_SUFFIXES):
            _add_export_file(files, f"templates/{relative}", source.read_live(origin), origin)
    verify_template_resource_closure(files)

    # Full cjgui-app-dev snapshot: scripts, references and assets travel with
    # the package so an external consumer can identify/lookup with this version.
    skill_root = extra_skill_source or SKILL
    for origin in source.list_live(skill_root):
        relative = origin.removeprefix(skill_root + "/")
        _add_export_file(files, f"skill/cjgui-app-dev/{relative}",
                         source.read_live(origin), origin)

    # Package documentation.
    for origin in source.list_live(DOCS):
        relative = origin.removeprefix(DOCS + "/")
        _add_export_file(files, f"docs/{relative}", source.read_live(origin), origin)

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
        "source_mode": source.mode,
        "cangjie_sdk": sdk_version,
        "framework_optimization": 0,
        "framework_build": "windows staged codegen (frontend, opt O0, llc O1), cjpm consumer link",
        "native_bridge": "windows x64 (D3D11 / WIC)",
        "windows_renderer_source": renderer_source_record(source.mode),
        "skill_version": skill_version,
        "core_source": f"commit {source.commit}",
        "framework_source_list": "framework/framework-sources.txt is generated from the recursive production set actually exported",
        "framework_source_count": len(framework_names),
        "framework_filename_max_chars": MAX_EXPORT_CJ_FILENAME,
        "framework_shortened_source_count": shortened_count,
        "native_source": "22-file split_v1 closure from the exported revision; live tree whitelist checked and, in git_revision mode, byte-identical to the revision",
        "shared_operation_core_source": f"production sources, Python clients and guides from commit {source.commit}",
        "rule_set_application_source": f"commit {source.commit}",
        "shared_public_client": "framework/shared_operation_core/client.py from the same revision; Windows owner/private-DACL descriptor verification retained in that client",
        "shared_public_client_collection_helpers": ["collection_index_declaration", "collection_index_offscreen", "collection_index_unescape", "parse_collection_index", "read_collection_index"],
        "sdk_entry_source": "working tree at export time (tools, templates, skill, docs); recorded per file",
        "template_resources": "each starter ships the workingDirectory folder and every relative image its sources reference; the exporter refuses an incomplete template",
        "templates_runtime_state_excluded": sorted(TEMPLATE_RUNTIME_STATE),
        "document_capability": "shared_operation_core shared_text_document*.cj + framework composable_ui_ui_document*.cj from the exported revision; typed document client from the same revision",
        "document_client_entry": "templates/document_workbench/client.py (copied by create_app.ps1 into every workbench app; validates the recorded SDK manifest pin and uses the SDK typed client)",
        "workspace_capability": "multi-window Windows host + per-view context + targeted generated-UI provider/transport + bounded work session from the exported revision",
        "workspace_client_entries": ["framework/shared_operation_core/cjgui_generated_client.py",
                                      "framework/shared_operation_core/cjgui_generated_edit.py",
                                      "framework/shared_operation_core/cjgui_ui_document.py"],
        "window_host": "framework/src/windows_workspace_host.cj (CjguiWindowsWorkspaceHost, experimental)",
        "workspace_v2": "prototype-host template ships the Windows platform branch for declared multi-window workspaces (prototype.json windows[]): shared PrototypeWorkspaceSession/PrototypeWorkspaceMultiHost over CjguiWindowsWorkspaceHost, one single-window host per declared window, public connection started after the windows open; sample project templates/prototype_host/workspace-project; see docs/SUPPORT.md for the verified scope",
        "prebuilt_binaries": False,
        "support": "docs/SUPPORT.md",
    }
    _add_export_file(files, VERSION,
                     (json.dumps(version, indent=2, ensure_ascii=False) + "\n").encode(),
                     "generated")
    # The dynamic list must describe exactly the framework sources in the
    # package: no test file, no stale name and no silently missing file.
    exported_framework = {path.removeprefix("framework/src/") for path in files
                          if path.startswith("framework/src/")}
    if exported_framework != set(framework_names):
        raise ValueError("framework source list does not match the exported framework sources")
    if any(name.endswith("_test.cj") for name in framework_names):
        raise ValueError("test sources must not be exported")
    # Hard cap for the Windows toolchain and common MAX_PATH budgets: no member
    # name may exceed 180 characters, no `.cj` name may exceed 140.
    for path in files:
        name = PurePosixPath(path).name
        if len(name) > MAX_EXPORT_FILENAME:
            raise ValueError(
                f"exported filename exceeds {MAX_EXPORT_FILENAME} characters: {path}")
        if name.endswith(".cj") and len(name) > MAX_EXPORT_CJ_FILENAME:
            raise ValueError(
                f"exported Cangjie filename exceeds {MAX_EXPORT_CJ_FILENAME} "
                f"characters: {path}")
    _verify_unique_export_paths(files)
    source.verify_unchanged()
    return files, version


def _is_reparse(stat_result):
    """True for a Windows reparse point (junction or mount point)."""
    return bool(getattr(stat_result, "st_file_attributes", 0) & FILE_ATTRIBUTE_REPARSE_POINT)


def _path_is_link(path):
    if path.is_symlink():
        return True
    try:
        stat_result = path.stat(follow_symlinks=False)
    except OSError:
        return False
    return _is_reparse(stat_result)


def _is_macos_system_root_alias(path):
    """True only for macOS' three fixed root aliases (/tmp, /var, /etc).

    `tempfile.TemporaryDirectory()` normally lives behind `/var -> private/var`
    on macOS, and `/tmp -> private/tmp`; refusing every linked prefix would
    refuse every normal temporary directory. Only these three system-owned
    aliases are exempt, and only when the link target is exactly the expected
    `private/<name>`. A link a user creates (including under /private/tmp) is
    never exempt.
    """
    if sys.platform != "darwin":
        return False
    if path not in (Path("/tmp"), Path("/var"), Path("/etc")):
        return False
    if not path.is_symlink():
        return False
    try:
        return os.readlink(path) == f"private/{path.name}"
    except OSError:
        return False


def _validate_output_path(output, label="output"):
    """Refuse a leaf link or a linked ancestor without resolving the path.

    `main()` and `write_export()` both call this before they read, stage or
    rename anything below the output. The leaf object is checked as passed in
    (so a Windows junction modeled on the exact output path is caught), then
    every lexical prefix is walked from the anchor. `..` parts are stepped
    through rather than collapsed, so `parent-link/../other/sdk` is refused at
    `parent-link` before `resolve()` could hide the link. The three fixed
    macOS root aliases are the only links that are allowed through; each one is
    stepped into its real target, so a following `..` lands on the real parent
    (`/tmp/..` is `/private`, never `/`). The validated physical path is
    returned for the caller to use directly. `label` names the path in errors;
    the physical source exporter reuses this for `--output` and
    `--windows-native-sdk` without duplicating the walk.
    """
    if _path_is_link(output):
        raise ValueError(f"{label} must not be a symbolic link: {output}")

    def _step_validated(current, part, original):
        if part in ("", "."):
            return current
        if part == "..":
            parent = current.parent
            if parent == current:
                return current
            if _path_is_link(parent):
                if _is_macos_system_root_alias(parent):
                    parent = parent.parent / os.readlink(parent)
                else:
                    raise ValueError(
                        f"{label} must not traverse a symbolic link or junction: "
                        f"{parent} ({original})")
            return parent
        nxt = current / part
        if _path_is_link(nxt):
            if _is_macos_system_root_alias(nxt):
                nxt = nxt.parent / os.readlink(nxt)
            else:
                raise ValueError(
                    f"{label} must not traverse a symbolic link or junction: "
                    f"{nxt} ({original})")
        return nxt

    if output.is_absolute():
        current = Path(output.anchor)
        parts = output.parts[1:]
    else:
        cwd = Path.cwd()
        current = Path(cwd.anchor)
        for part in cwd.parts[1:]:
            current = _step_validated(current, part, output)
        parts = output.parts
    for part in parts:
        current = _step_validated(current, part, output)
    return current


def _entry_is_link(entry):
    return entry.is_symlink() or _is_reparse(entry.stat(follow_symlinks=False))


def _scan_export_tree(output):
    """List the export's files and directories, refusing links and specials."""
    files, directories = set(), set()
    pending = [output]
    while pending:
        directory = pending.pop()
        with os.scandir(directory) as entries:
            for entry in entries:
                path = Path(entry.path)
                relative = path.relative_to(output).as_posix()
                if _entry_is_link(entry):
                    raise ValueError(f"output contains a symbolic link: {relative}")
                if entry.is_dir(follow_symlinks=False):
                    directories.add(relative)
                    pending.append(path)
                elif entry.is_file(follow_symlinks=False):
                    files.add(relative)
                else:
                    raise ValueError(f"output contains a special file: {relative}")
    return files, directories


def _valid_export_path(path):
    """True for a relative POSIX path the Windows receiver can publish.

    `Assert-Sdk` accepts only `[A-Za-z0-9_./-]+`; Win32 paths additionally trim
    trailing dots and spaces from every segment and reserve the DOS device
    names, so `sol_alias.md.` would alias `sol_alias.md` and `con.cj` would
    address the console device on an ordinary Windows path.
    """
    if not isinstance(path, str) or not path or not EXPORT_PATH_CHARS.fullmatch(path):
        return False
    parts = path.split("/")
    return all(part not in ("", ".", "..") and not part.endswith((".", " "))
               and part.split(".", 1)[0].upper() not in WINDOWS_RESERVED_DEVICE_NAMES
               for part in parts)


def verify_export(output):
    """Verify an existing export byte for byte before it may be replaced.

    Every check runs before the caller writes, removes or renames anything
    below `output`, so a modified package is refused with its files untouched.
    The whole tree is checked, not just the path set: a same-name edit of a
    retired file, an extra file, an extra directory or a link is invisible to a
    name-only comparison but must never be deleted by `--replace`.

    After every recorded member byte and hash has been checked, the identity
    fields shared by the manifest and `VERSION.json` must also agree: a
    one-character edit of, say, `package_version` leaves both row digests
    valid, so only this cross-check can tell that the package contradicts
    itself.
    """
    if _path_is_link(output):
        raise ValueError(f"output must not be a symbolic link: {output}")
    if not output.is_dir():
        raise ValueError(f"output is not a directory: {output}")
    found, directories = _scan_export_tree(output)
    if MANIFEST not in found:
        raise ValueError(f"output exists without an owned manifest: {output}")
    lock_path = output / MANIFEST
    try:
        lock = json.loads(lock_path.read_bytes())
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ValueError(f"output manifest is not valid JSON: {lock_path}") from error
    if not isinstance(lock, dict):
        raise ValueError(f"output manifest is not an object: {lock_path}")
    missing = [field for field in (*MANIFEST_FIELDS, *MANIFEST_DIGESTS) if field not in lock]
    if missing:
        raise ValueError(f"output manifest is missing fields {missing}: {lock_path}")
    if type(lock["format"]) is not int or lock["format"] != 1:
        raise ValueError(f"output manifest has an unsupported format: {lock_path}")
    for field in MANIFEST_FIELDS[1:-1]:
        if not isinstance(lock[field], str) or not lock[field]:
            raise ValueError(f"output manifest field {field!r} is not a non-empty string: {lock_path}")
    rows = lock["files"]
    if not isinstance(rows, list) or not rows:
        raise ValueError(f"output manifest carries no file rows: {lock_path}")
    expected = set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError(f"output manifest carries a non-object row: {lock_path}")
        missing = [field for field in ("path", "bytes", "sha256", "origin") if field not in row]
        if missing:
            raise ValueError(f"output manifest row is missing fields {missing}: {lock_path}")
        path = row["path"]
        if not isinstance(path, str) or not path:
            raise ValueError(f"output manifest carries an invalid path: {path!r}")
        if path.lower() == MANIFEST.lower() or path.casefold() == MANIFEST.casefold():
            raise ValueError(f"output manifest lists itself: {path}")
        if path in expected:
            raise ValueError(f"output manifest repeats a path: {path}")
        expected.add(path)
        if type(row["bytes"]) is not int or row["bytes"] < 0:
            raise ValueError(f"output manifest carries an invalid size for {path}")
        if not isinstance(row["sha256"], str) or not SHA256_HEX.fullmatch(row["sha256"]):
            raise ValueError(f"output manifest carries an invalid sha256 for {path}")
        if not isinstance(row["origin"], str) or not row["origin"]:
            raise ValueError(f"output manifest carries an invalid origin for {path}")
    # The same three-stage tree check the writer precheck uses: manifest rows
    # must not repeat ignoring case, alias a Windows path, or set a file and a
    # parent directory against each other; only then is each row's identity
    # digest and the on-disk tree checked below.
    _verify_export_path_tree(
        ((row["path"], row["origin"]) for row in rows), manifest_mode=True)
    for field, label in (("exported_content_sha256", "path"), ("source_content_sha256", "origin")):
        digest = sha256("\n".join(f'{row[label]} {row["sha256"]}' for row in rows).encode())
        if lock[field] != digest:
            raise ValueError(f"output manifest {field} does not match its rows: {lock_path}")
    want = expected | {MANIFEST}
    extra_files = sorted(found - want)
    missing_files = sorted(want - found)
    if extra_files or missing_files:
        raise ValueError(f"output contents were edited (missing {missing_files}, "
                         f"extra {extra_files}); choose a different output path: {output}")
    expected_directories = set()
    for path in want:
        parent = PurePosixPath(path).parent
        while parent != PurePosixPath("."):
            expected_directories.add(parent.as_posix())
            parent = parent.parent
    extra_directories = sorted(directories - expected_directories)
    missing_directories = sorted(expected_directories - directories)
    if extra_directories or missing_directories:
        raise ValueError(f"output directories were edited (missing {missing_directories}, "
                         f"extra {extra_directories}): {output}")
    for row in rows:
        path = output / row["path"]
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"output entry is not a regular file: {row['path']}")
        if path.stat().st_size != row["bytes"]:
            raise ValueError(f"output entry size changed: {row['path']}")
        if sha256(path.read_bytes()) != row["sha256"]:
            raise ValueError(f"output entry content changed: {row['path']}")
    # Every member above, including VERSION.json, now has its recorded bytes.
    # The two identity records must agree on the fields they share; a typo in
    # either leaves the file hashes intact and is otherwise undetectable.
    if VERSION not in expected:
        raise ValueError(f"output manifest is missing {VERSION}: {lock_path}")
    version_path = output / VERSION
    try:
        version_doc = json.loads(version_path.read_bytes())
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ValueError(f"output {VERSION} is not a valid JSON object: {version_path}") from error
    if not isinstance(version_doc, dict):
        raise ValueError(f"output {VERSION} is not a valid JSON object: {version_path}")
    for field in MANIFEST_FIELDS[1:-1]:
        if type(version_doc.get(field)) is not str or version_doc[field] != lock[field]:
            raise ValueError(f"output manifest {field} does not match {VERSION}: "
                             f"{lock[field]!r} != {version_doc.get(field)!r}")
    return lock


def write_export(files, version, output, replace):
    output = _validate_output_path(output)
    _verify_unique_export_paths(files)
    old_rows = {}
    if output.exists():
        if not replace:
            raise ValueError(f"output exists; pass --replace to update an intact export: {output}")
        if not output.is_dir():
            raise ValueError(f"output is not a directory: {output}")
        old_rows = {row["path"]: row["sha256"] for row in verify_export(output)["files"]}
    written = [path for path, (data, _) in sorted(files.items())
               if old_rows.get(path) != sha256(data)]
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
    output.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=f".{output.name}-export-", dir=output.parent))
    try:
        fresh = staging / "package"
        fresh.mkdir()
        for path, (data, _) in sorted(files.items()):
            destination = fresh / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
        (fresh / MANIFEST).write_bytes(lock_bytes)
        # Verify the staged new tree before touching the old package: a disk
        # write anomaly must leave `output` byte-identical and exit non-zero.
        verify_export(fresh)
        if output.exists():
            # Verify once more right before promotion: an edit made while the
            # fresh tree was staged still leaves the previous export intact.
            verify_export(output)
            previous = output.parent / f".{output.name}-previous-{uuid.uuid4().hex[:12]}"
            os.replace(output, previous)
            try:
                os.replace(fresh, output)
            except BaseException:
                if not output.exists():
                    try:
                        os.replace(previous, output)
                    except OSError:
                        print(f"Previous export retained at {previous}", file=sys.stderr)
                raise
            shutil.rmtree(previous)
        else:
            os.replace(fresh, output)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return {"source": str(output), "manifest_sha256": sha256(lock_bytes),
            "written": len(written), "files": len(lock["files"]),
            "package_version": version["package_version"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--package-version", default="20261112.preview1")
    parser.add_argument("--sdk-version", default=DEFAULT_SDK, choices=("1.1.3", "1.1.5"))
    parser.add_argument("--source-revision", default=DEFAULT_SOURCE_REVISION,
                        help="Git revision to export; defaults to the current HEAD. "
                             "Pass a full commit SHA for a release export.")
    parser.add_argument("--source-tree", action="store_true",
                        help="export the working tree instead of a commit (local experiments only)")
    parser.add_argument("--replace", action="store_true")
    parser.add_argument("--skill-source", help="alternative cjgui-app-dev source root (repo-relative)")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    output = _validate_output_path(args.output)
    revision = None if args.source_tree else args.source_revision
    files, version = collect(args.sdk_version, args.package_version, revision, args.skill_source)
    if args.dry_run:
        print(json.dumps(version, indent=2, ensure_ascii=False))
        return 0
    result = write_export(files, version, output, args.replace)
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
