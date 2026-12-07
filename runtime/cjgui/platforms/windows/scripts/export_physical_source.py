#!/usr/bin/env python3
"""Freeze the CJGUI mixed-form Windows build inputs without building them."""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import uuid

# Reuse the SDK exporter's link/junction walk so both entry points refuse a
# leaf link, a linked ancestor, `link/../real` and modeled Windows junctions
# before any read, write, directory creation or `resolve()`.
from export_windows_sdk import _validate_output_path


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[4]
FRAMEWORK = "runtime/cjgui"
LINUX_LIST = f"{FRAMEWORK}/platforms/linux/framework-sources.txt"
SHARED = f"{FRAMEWORK}/shared_operation_core"
DOMAIN = f"{FRAMEWORK}/examples/notification_threshold_application"
TEMPLATE = f"{FRAMEWORK}/templates/application/mixed_form"
APP_MANIFEST = f"{TEMPLATE}/linux/cjpm.toml"
APP_NAME = "cjgui_windows_mixed_form_app"
BASE_REVISION = "2258623f6c77b77717afd0ae678cf54b12bc87ff"
SDK_VERSION = "1.1.3"
MANIFEST = "source-manifest.json"
NATIVE = f"{FRAMEWORK}/platforms/windows/native"
NATIVE_SDK_PROFILE = "windows-x64-dev-preview"
NATIVE_SDK_LAYOUT = "split_v1"
NATIVE_SDK_RENDERER_UNIT = re.compile(r"cjgui_windows_renderer_[a-z0-9_]+\.c\Z")
NATIVE_SDK_SIBLING_SOURCES = (
    "cjgui_windows_wic.c",
    "cjgui_windows_platform_answers.c",
    "cjgui_windows_system_services.c",
)
NATIVE_SDK_NATIVE_HEADERS = (
    "native/src/cjgui_windows_renderer_internal.h",
    "native/src/cjgui_windows_wic.h",
    "native/include/cjgui_internal_renderer.h",
)
NATIVE_SDK_MONOLITH = "native/src/cjgui_windows_renderer.c"
LINK_FLAGS = ("--gc-sections -ld3d11 -ld3dcompiler -ldxgi -ldxguid -ldwrite -limm32 "
              "-luuid -luser32 -lgdi32 -ladvapi32 -lole32 -lwindowscodecs -lws2_32")


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def git(*args):
    return subprocess.check_output(["git", "-C", str(REPO), *args])


class Source:
    def __init__(self, revision):
        self.commit = git("rev-parse", "--verify", f"{revision or 'HEAD'}^{{commit}}").decode().strip()
        self.frozen = None
        self.reads = {}
        if revision:
            paths = [f"{FRAMEWORK}/src", f"{FRAMEWORK}/cjpm.toml", LINUX_LIST, SHARED,
                     DOMAIN, TEMPLATE, NATIVE, f"{FRAMEWORK}/native/cjgui_internal_renderer.h"]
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

    def verify_unchanged(self):
        if self.frozen is None:
            for path, expected in self.reads.items():
                if sha256((REPO / path).read_bytes()) != expected:
                    raise ValueError(f"source changed while freezing: {path}")


def manifest_source_list(data):
    names = data.decode().splitlines()
    if len(names) != len(set(names)) or any(
        not name.endswith(".cj") or name.endswith("_test.cj") or Path(name).name != name
        for name in names
    ):
        raise ValueError("expected unique production source basenames in framework source list")
    return names


def manifest_text(name, dependencies, *, executable=False, sdk_version=SDK_VERSION, framework_opt=0):
    lines = [
        "# Windows x64 configuration for the frozen source package.",
        "[package]",
        f'cjc-version = "{sdk_version}"',
        f'name = "{name}"',
        'version = "0.0.0"',
        f'output-type = "{"executable" if executable else "static"}"',
        'src-dir = "src"',
    ]
    if name == "cjgui":
        options = ["--cfg cjgui_ohos_slider_capture=off"]
        if framework_opt:
            options.insert(0, f"-O{framework_opt}")
        lines.append(f'compile-option = "{" ".join(options)}"')
    if executable:
        lines += [f'link-option = "{LINK_FLAGS}"']
    lines += ["", "[dependencies]"]
    lines += [f'{dep} = {{ path = "{path}" }}' for dep, path in dependencies.items()]
    if executable or name == "cjgui":
        path = "../framework/native/lib" if executable else "./native/lib"
        lines += ["", "[ffi.c]", f'cjgui_internal_renderer = {{ path = "{path}" }}']
    return ("\n".join(lines) + "\n").encode()


def json_object(raw, label):
    try:
        value = json.loads(raw)
    except ValueError as error:
        raise ValueError(f"{label} is not valid JSON: {error}") from None
    if not isinstance(value, dict):
        raise ValueError(f"{label} must be a JSON object")
    return value


def manifest_rows(manifest, label):
    rows = manifest.get("files")
    if not isinstance(rows, list) or not rows:
        raise ValueError(f"{label} contains no files")
    indexed = {}
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError(f"{label} contains a non-object file row")
        path = row.get("path")
        if (not isinstance(path, str) or not path or "\\" in path
                or path.startswith("/") or path.endswith("/") or "//" in path
                or any(part in ("", ".", "..") for part in path.split("/"))
                or any(ord(char) < 32 for char in path)):
            raise ValueError(f"{label} contains an invalid path: {path!r}")
        if path in indexed:
            raise ValueError(f"{label} contains a duplicate path: {path}")
        size, digest = row.get("bytes"), row.get("sha256")
        if (not isinstance(size, int) or isinstance(size, bool) or size < 0
                or not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest)):
            raise ValueError(f"{label} row has an invalid size or SHA-256: {path}")
        indexed[path] = row
    return indexed


def read_indexed_file(root, relative, row, label):
    path = root / relative
    if path.is_symlink() or not path.is_file() or path.resolve() != path:
        raise ValueError(f"{label} is not a regular file: {relative}")
    data = path.read_bytes()
    digest = sha256(data)
    if len(data) != row["bytes"] or digest != row["sha256"]:
        raise ValueError(f"{label} bytes differ from the manifest: {relative}")
    return data, digest


def load_native_sdk(root, expected_manifest_sha256):
    """Verify a split_v1 SDK package and return only its indexed native bytes."""
    root = Path(root)
    if root.is_symlink() or not root.is_dir():
        raise ValueError("native SDK root must be a regular directory")
    root = root.resolve()
    expected = (expected_manifest_sha256 or "").lower()
    if not re.fullmatch(r"[0-9a-f]{64}", expected):
        raise ValueError("expected native SDK manifest SHA-256 must be 64 hexadecimal digits")
    manifest_path = root / MANIFEST
    if manifest_path.is_symlink() or not manifest_path.is_file() or manifest_path.resolve() != manifest_path:
        raise ValueError(f"native SDK manifest is not a regular file: {manifest_path}")
    raw_manifest = manifest_path.read_bytes()
    if sha256(raw_manifest) != expected:
        raise ValueError("native SDK manifest SHA-256 does not match the expected pin")
    manifest = json_object(raw_manifest, "native SDK source manifest")
    if manifest.get("format") != 1:
        raise ValueError("unsupported native SDK source manifest format")
    rows = manifest_rows(manifest, "native SDK source manifest")

    if "VERSION.json" not in rows:
        raise ValueError("native SDK source manifest does not index VERSION.json")
    raw_version, version_sha = read_indexed_file(
        root, "VERSION.json", rows["VERSION.json"], "native SDK VERSION.json")
    version = json_object(raw_version, "native SDK VERSION.json")
    for field in ("profile", "package", "package_version", "source_commit", "cangjie_sdk"):
        value = version.get(field)
        if not isinstance(value, str) or not value:
            raise ValueError(f"native SDK VERSION.json has no valid {field}")
        if manifest.get(field) != value:
            raise ValueError(f"native SDK manifest and VERSION.json disagree on {field}")
    if version.get("profile") != NATIVE_SDK_PROFILE:
        raise ValueError(f"unexpected native SDK profile: {version.get('profile')!r}")
    if version.get("cangjie_sdk") not in ("1.1.3", "1.1.5"):
        raise ValueError(f"unsupported native SDK version: {version.get('cangjie_sdk')!r}")

    source = version.get("windows_renderer_source")
    if not isinstance(source, dict):
        raise ValueError("native SDK VERSION.json has no windows_renderer_source object")
    if source.get("layout") != NATIVE_SDK_LAYOUT:
        raise ValueError(f"unexpected Windows renderer layout: {source.get('layout')!r}")
    units = source.get("units")
    if (not isinstance(units, list) or len(units) != 15
            or any(not isinstance(name, str) for name in units)
            or len(set(units)) != 15 or units != sorted(units)
            or any(not NATIVE_SDK_RENDERER_UNIT.fullmatch(name) for name in units)):
        raise ValueError("native SDK windows_renderer_source must list 15 sorted unique renderer basenames")

    expected_paths = {f"native/src/{name}" for name in units}
    expected_paths.update(f"native/src/{name}" for name in NATIVE_SDK_SIBLING_SOURCES)
    expected_paths.update(NATIVE_SDK_NATIVE_HEADERS)
    if len(expected_paths) != 21:
        raise ValueError("the split native SDK closure must contain exactly 21 files")
    native_rows = {path: row for path, row in rows.items() if path.startswith("native/")}
    monolith = root / NATIVE_SDK_MONOLITH
    if NATIVE_SDK_MONOLITH in native_rows or monolith.is_symlink() or monolith.exists():
        raise ValueError("native SDK closure contains the legacy renderer monolith")
    missing = sorted(expected_paths - set(native_rows))
    unexpected = sorted(set(native_rows) - expected_paths)
    if missing or unexpected:
        raise ValueError(f"native SDK closure mismatch; missing={missing}, unexpected={unexpected}")

    native_root = root / "native"
    if native_root.is_symlink() or not native_root.is_dir() or native_root.resolve() != native_root:
        raise ValueError("native SDK native root is not a regular directory")
    actual = set()
    for directory, directories, filenames in os.walk(native_root, followlinks=False):
        for name in directories:
            path = Path(directory) / name
            if path.is_symlink():
                raise ValueError(
                    f"native SDK native tree contains a symlink: {path.relative_to(root).as_posix()}")
        for name in filenames:
            path = Path(directory) / name
            if path.is_symlink():
                raise ValueError(
                    f"native SDK native tree contains a symlink: {path.relative_to(root).as_posix()}")
            actual.add(path.relative_to(root).as_posix())
    if actual != expected_paths:
        raise ValueError(
            f"native SDK native tree mismatch; found={sorted(actual)}, expected={sorted(expected_paths)}")

    files = {}
    for path in sorted(expected_paths):
        data, digest = read_indexed_file(root, path, native_rows[path], "native SDK native file")
        files[path] = (data, f"sdk:{path}", digest)
    metadata = {
        "manifest_sha256": expected,
        "version_sha256": version_sha,
        "package": version["package"],
        "package_version": version["package_version"],
        "source_commit": version["source_commit"],
        "cangjie_sdk": version["cangjie_sdk"],
        "layout": NATIVE_SDK_LAYOUT,
        "units": list(units),
    }
    return files, metadata


def build_inputs(source, windows_client=None, sdk_version=SDK_VERSION, windows_renderer=None, framework_opt=0,
                 windows_native_sdk=None, native_sdk_manifest_sha256=None):
    files = {}

    def add(path, origin, data=None):
        if data is None:
            data = source.read(origin)
        files[path] = (data, origin, source.reads[origin])

    extra_path = HERE / "physical-framework-sources-extra.txt"
    extra = extra_path.read_bytes()
    base = source.read(LINUX_LIST)
    backports_path = HERE / "framework-backports.json"
    backports = backports_path.read_bytes()
    names = sorted(set(manifest_source_list(base) + manifest_source_list(extra)))
    for name in names:
        origin = f"{FRAMEWORK}/src/{name}"
        data = source.read(origin)
        for patch in json.loads(backports):
            if patch["origin"] != origin:
                continue
            before, after = patch["before"].encode(), patch["after"].encode()
            if data.count(before) == 1:
                data = data.replace(before, after)
            elif data.count(after) != 1:
                raise ValueError(f"shared backport context changed: {origin}")
        add(f"framework/src/{name}", origin, data)

    for root, destination in ((SHARED, "framework/shared_operation_core"),
                              (DOMAIN, "framework/examples/notification_threshold_application")):
        for path in source.package_files(root):
            add(f"{destination}/{path.removeprefix(root + '/')}", path)
        origin = f"{root}/cjpm.toml"
        manifest = source.read(origin)
        if tomllib.loads(manifest.decode())["package"]["cjc-version"] != SDK_VERSION:
            raise ValueError(f"source SDK changed: {origin}")
        add(f"{destination}/cjpm.toml", origin,
            manifest.replace(f'cjc-version = "{SDK_VERSION}"'.encode(),
                             f'cjc-version = "{sdk_version}"'.encode()))

    framework_origin = f"{FRAMEWORK}/cjpm.toml"
    framework_config = tomllib.loads(source.read(framework_origin).decode())
    app_config = tomllib.loads(source.read(APP_MANIFEST).decode())
    if (framework_config["package"]["cjc-version"] != SDK_VERSION
            or app_config["package"]["cjc-version"] != SDK_VERSION
            or set(framework_config["dependencies"]) != {"cjgui_shared_operation_core"}
            or set(app_config["dependencies"]) != {"cjgui", "cjgui_shared_operation_core",
                                                    "cjgui_notification_threshold_application"}):
        raise ValueError("source package dependencies or SDK changed; inspect the Windows configuration")
    add("framework/cjpm.toml", framework_origin, manifest_text("cjgui", {
        "cjgui_shared_operation_core": "./shared_operation_core",
    }, sdk_version=sdk_version, framework_opt=framework_opt))
    add("app/cjpm.toml", APP_MANIFEST, manifest_text(APP_NAME, {
        "cjgui": "../framework",
        "cjgui_shared_operation_core": "../framework/shared_operation_core",
        "cjgui_notification_threshold_application": "../framework/examples/notification_threshold_application",
    }, executable=True, sdk_version=sdk_version))

    template = f"{TEMPLATE}/src/main.cj"
    app = source.read(template).decode()
    for before, after in (
        ("Thin Linux mixed-form consumer", "Thin Windows mixed-form consumer"),
        ("package cjgui_linux_mixed_form_app", f"package {APP_NAME}"),
        ("Linux 手写 + 运行时生成表单", "Windows 手写 + 运行时生成表单"),
        ("Linux 混合表单公开客户端", "Windows 混合表单公开客户端"),
        ("linux-mixed-form-client-20261021", "windows-mixed-form-client-20261021"),
        ("CJGUI Linux 混合表单", "CJGUI Windows 混合表单"),
        ("上方为手写控件，下方生成区域由外部客户端按 catalog 提交；字段、按钮与草稿均属于同一 owner。",
         "上下两区编辑同一份通知草稿。"),
        ("        let theme = CjguiComposableUiTheme.beaconDark()\n"
         "        let draft = domain.draftSnapshot()\n"
         "        let current = domain.notificationSnapshot()\n",
         "        let theme = CjguiComposableUiTheme.beaconDark()\n"
         "        let draft = domain.draftSnapshot()\n"
         "        let feedback = if (statusContextVersion == draft.contextVersion) {\n"
         "            status\n"
         "        } else {\n"
         "            draft.statusMessage\n"
         "        }\n"),
        ("${status} · 草稿 v${draft.draftVersion} / 已应用 v${current.version}",
         "${feedback} · 草稿 v${draft.draftVersion} / 已应用 v${draft.appliedConfigVersion}"),
        ("手写按钮已应用草稿 v${domain.notificationSnapshot().version}", "手写按钮已应用草稿"),
        ('    private var status: String = "手写区域与运行时生成区域共用同一草稿；生成结构来自公共协议。"',
         '    private var status: String = ""\n'
         '    private var statusContextVersion: Int64 = -1'),
        ('        localRevision += 1\n        println("CJGUI_MIXED_APPLY',
         '        statusContextVersion = domain.draftSnapshot().contextVersion\n'
         '        localRevision += 1\n        println("CJGUI_MIXED_APPLY'),
        ('        localRevision += 1\n        return CjguiComposableUiDispatchResult(false)',
         '        statusContextVersion = domain.draftSnapshot().contextVersion\n'
         '        localRevision += 1\n        return CjguiComposableUiDispatchResult(false)'),
        ("    private var localRevision", "    private let viewport = CjguiComposableUiScrollViewport()\n"
         "    private var localRevision"),
        ("        host.add(root)", '        let scroll = cjguiComposableScrollArea(101, "mixed-scroll", viewport,\n'
         '            CjguiComposableUiStyle(growX: 1, growY: 1))\n'
         '        scroll.add(root)\n'
         '        host.add(scroll)'),
    ):
        if app.count(before) != 1:
            raise ValueError(f"mixed-form platform label changed: {before}")
        app = app.replace(before, after)
    add("app/src/main.cj", template, app.encode())
    add("app/client.py", f"{TEMPLATE}/client.py")
    for name in ("client.py", "cjgui_generated_client.py"):
        add(f"framework/shared_operation_core/{name}", f"{SHARED}/{name}")
    if windows_client is not None:
        data = windows_client.read_bytes()
        origin = windows_client.relative_to(REPO) if windows_client.is_relative_to(REPO) else windows_client
        files["framework/shared_operation_core/client.py"] = (data, origin.as_posix(), sha256(data))
    native_sdk = None
    if windows_native_sdk is not None:
        native, native_sdk = load_native_sdk(windows_native_sdk, native_sdk_manifest_sha256)
        files.update(native)
    else:
        for name in ("cjgui_windows_renderer.c", "cjgui_windows_wic.c",
                     "cjgui_windows_wic.h", "cjgui_windows_platform_answers.c"):
            add(f"native/src/{name}", f"{NATIVE}/{name}")
        if windows_renderer is not None:
            data = windows_renderer.read_bytes()
            origin = (windows_renderer.relative_to(REPO) if windows_renderer.is_relative_to(REPO)
                      else windows_renderer)
            files["native/src/cjgui_windows_renderer.c"] = (data, origin.as_posix(), sha256(data))
        add("native/include/cjgui_internal_renderer.h", f"{FRAMEWORK}/native/cjgui_internal_renderer.h")
    for name in ("build_physical.ps1", "run_physical.ps1"):
        script = HERE / name
        data = script.read_bytes()
        files[name] = (data, script.relative_to(REPO).as_posix(), sha256(data))
    source.verify_unchanged()
    lock = {
        "format": 1, "application": APP_NAME, "source_sdk": SDK_VERSION, "sdk": sdk_version,
        "source_commit": source.commit,
        "framework_optimization": framework_opt,
        "source_mode": "git_revision" if source.frozen is not None else "working_tree",
        "backports_sha256": sha256(backports),
        "source_list_sha256": {LINUX_LIST: sha256(base), extra_path.relative_to(REPO).as_posix(): sha256(extra)},
        "files": [
            {"path": path, "bytes": len(data), "sha256": sha256(data),
             "origin": origin, "origin_sha256": original_sha}
            for path, (data, origin, original_sha) in sorted(files.items())
        ],
    }
    if native_sdk is not None:
        lock["native_sdk"] = native_sdk
        lock["native_sdk_manifest_sha256"] = native_sdk["manifest_sha256"]
    return files, (json.dumps(lock, indent=2, ensure_ascii=False) + "\n").encode()


def verify_snapshot(output, expected_lock):
    lock_path = output / MANIFEST
    if lock_path.is_symlink() or not lock_path.is_file():
        raise ValueError(f"output exists without an owned source manifest: {output}")
    original = lock_path.read_bytes()
    lock = json.loads(original)
    rows = lock["files"]
    expected = {row["path"] for row in rows}
    found = {p.relative_to(output).as_posix() for p in output.rglob("*") if p.is_file() or p.is_symlink()}
    if lock["format"] != 1 or lock["application"] != APP_NAME or found != expected | {MANIFEST}:
        raise ValueError(f"output contents changed: {output}")
    for row in rows:
        path = output / row["path"]
        if (path.resolve() != path or path.stat().st_size != row["bytes"]
                or sha256(path.read_bytes()) != row["sha256"]):
            raise ValueError(f"snapshot input changed: {path}")
    return original == expected_lock


def export(output, source, replace, windows_client=None, sdk_version=SDK_VERSION, windows_renderer=None,
           framework_opt=0, windows_native_sdk=None, native_sdk_manifest_sha256=None):
    # Both the output and the verified native SDK input go through the shared
    # lexical link walk before anything is read, created or resolved.
    output = _validate_output_path(output)
    if windows_native_sdk is not None:
        windows_native_sdk = _validate_output_path(windows_native_sdk, "--windows-native-sdk")
    files, lock = build_inputs(source, windows_client, sdk_version, windows_renderer, framework_opt,
                               windows_native_sdk, native_sdk_manifest_sha256)
    if output.exists():
        if verify_snapshot(output, lock):
            return lock, False
        if not replace:
            raise ValueError("source changed; use --replace for an intact earlier snapshot")
    output.parent.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(output.parent).free < 20 * 1024**3 + sum(len(row[0]) for row in files.values()):
        raise ValueError("free space after source export would fall below 20 GiB")
    with tempfile.TemporaryDirectory(prefix=".cjgui-source-", dir=output.parent) as work:
        fresh = Path(work) / "source"
        fresh.mkdir()
        for name, (data, _, _) in files.items():
            path = fresh / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        (fresh / MANIFEST).write_bytes(lock)
        # Keep the prior export outside the scratch directory until promotion succeeds.
        previous = output.parent / f".{output.name}-previous-{uuid.uuid4().hex[:12]}"
        if output.exists():
            verify_snapshot(output, lock)
            os.replace(output, previous)
        try:
            os.replace(fresh, output)
        except BaseException:
            if previous.exists() and not output.exists():
                try:
                    os.replace(previous, output)
                except OSError:
                    pass
            if previous.exists():
                print(f"Previous source retained at {previous}", file=sys.stderr)
            raise
        if previous.exists():
            shutil.rmtree(previous)
    return lock, True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=REPO / "work/windows-physical-20261111/source")
    origin = parser.add_mutually_exclusive_group()
    origin.add_argument("--revision", default=BASE_REVISION,
                        help="freeze tracked framework inputs from this Git revision")
    origin.add_argument("--working-tree", action="store_true", help="explicitly freeze the current checkout")
    parser.add_argument("--windows-client", type=Path,
                        help="explicit same-version client.py overlay with Windows transport")
    native = parser.add_mutually_exclusive_group()
    native.add_argument("--windows-renderer", type=Path,
                        help="explicit single-file Windows renderer overlay for historical inputs")
    native.add_argument("--windows-native-sdk", type=Path,
                        help="verified Windows SDK package whose split_v1 native closure is the only native source")
    parser.add_argument("--expected-native-sdk-manifest-sha256",
                        help="required with --windows-native-sdk; SHA-256 of its source-manifest.json")
    parser.add_argument("--replace", action="store_true", help="replace an earlier intact export")
    parser.add_argument("--sdk-version", choices=("1.1.3", "1.1.5"), default=SDK_VERSION,
                        help="Windows-only SDK selection; source baseline stays 1.1.3")
    parser.add_argument("--framework-opt", choices=(0, 1), type=int, default=0,
                        help="compiler optimization for the derived Windows framework package")
    args = parser.parse_args()
    if (args.windows_native_sdk is None) != (args.expected_native_sdk_manifest_sha256 is None):
        parser.error("--windows-native-sdk and --expected-native-sdk-manifest-sha256 must be used together")
    if args.expected_native_sdk_manifest_sha256 is not None and not re.fullmatch(
            r"[0-9a-fA-F]{64}", args.expected_native_sdk_manifest_sha256):
        parser.error("--expected-native-sdk-manifest-sha256 must be 64 hexadecimal digits")
    try:
        # Validate every path before `resolve()`, source reads or the
        # repository-containment comparison can hide a link.
        output = _validate_output_path(args.output)
        if output == REPO or REPO.is_relative_to(output):
            raise ValueError("output must not be a symlink or contain the repository")
        client = args.windows_client.resolve() if args.windows_client else None
        renderer = args.windows_renderer.resolve() if args.windows_renderer else None
        sdk = None
        if args.windows_native_sdk is not None:
            sdk = _validate_output_path(args.windows_native_sdk, "--windows-native-sdk")
            if not sdk.is_dir():
                raise ValueError("--windows-native-sdk must be a directory")
        elif args.working_tree:
            monolith = REPO / NATIVE / "cjgui_windows_renderer.c"
            if not monolith.exists() and any((REPO / NATIVE).glob("cjgui_windows_renderer_*.c")):
                raise ValueError(
                    "the working tree already contains the split_v1 renderer; "
                    "pass --windows-native-sdk and its manifest pin")
        lock, written = export(output, Source(None if args.working_tree else args.revision),
                               args.replace, client, args.sdk_version, renderer, args.framework_opt,
                               sdk, args.expected_native_sdk_manifest_sha256)
        print(json.dumps({"source": str(output), "manifest_sha256": sha256(lock), "written": written}))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
