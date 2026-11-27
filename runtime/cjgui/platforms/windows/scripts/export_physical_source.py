#!/usr/bin/env python3
"""Freeze the CJGUI mixed-form Windows build inputs without building them."""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import uuid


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


def build_inputs(source, windows_client=None, sdk_version=SDK_VERSION, windows_renderer=None, framework_opt=0):
    files = {}

    def add(path, origin, data=None):
        if data is None:
            data = source.read(origin)
        files[path] = (data, origin, source.reads[origin])

    extra_path = HERE / "framework-sources-extra.txt"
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
    for name in ("cjgui_windows_renderer.c", "cjgui_windows_wic.c",
                 "cjgui_windows_wic.h", "cjgui_windows_platform_answers.c"):
        add(f"native/src/{name}", f"{NATIVE}/{name}")
    if windows_renderer is not None:
        data = windows_renderer.read_bytes()
        origin = windows_renderer.relative_to(REPO) if windows_renderer.is_relative_to(REPO) else windows_renderer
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
           framework_opt=0):
    files, lock = build_inputs(source, windows_client, sdk_version, windows_renderer, framework_opt)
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
    parser.add_argument("--windows-renderer", type=Path,
                        help="explicit Windows native overlay, without replacing shared E/H sources")
    parser.add_argument("--replace", action="store_true", help="replace an earlier intact export")
    parser.add_argument("--sdk-version", choices=("1.1.3", "1.1.5"), default=SDK_VERSION,
                        help="Windows-only SDK selection; source baseline stays 1.1.3")
    parser.add_argument("--framework-opt", choices=(0, 1), type=int, default=0,
                        help="compiler optimization for the derived Windows framework package")
    args = parser.parse_args()
    try:
        if args.output.is_symlink():
            raise ValueError("output must not be a symlink")
        output = args.output.resolve()
        if output == REPO or REPO.is_relative_to(output):
            raise ValueError("output must not be a symlink or contain the repository")
        client = args.windows_client.resolve() if args.windows_client else None
        renderer = args.windows_renderer.resolve() if args.windows_renderer else None
        lock, written = export(output, Source(None if args.working_tree else args.revision),
                               args.replace, client, args.sdk_version, renderer, args.framework_opt)
        print(json.dumps({"source": str(output), "manifest_sha256": sha256(lock), "written": written}))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
