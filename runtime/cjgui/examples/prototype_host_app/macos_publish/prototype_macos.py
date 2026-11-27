#!/usr/bin/env python3
"""Prepare a normal CJGUI prototype host and publish a declared project on macOS."""

import argparse
import ctypes
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time

KIT = Path(__file__).resolve().parent
AUTHOR_APP = "CJGUIPrototypeAuthor.app"
EXECUTABLE = "CJGUIPrototypeHost"
ORDINARY_ENTRY = b"main(args: Array<String>): Int64 { return prototypeHostMain(args) }\n"
TOOL_NAMES = ("cjgui_generated_edit.py", "cjgui_generated_client.py", "client.py", "cjgui_ui_document.py")
APP_CONFIG = "cjgui_macos_app.sh"
SDK_RUNNER = "scripts/run_macos_application.sh"
SDK_CONFIGURATOR = "scripts/macos_build_config.py"
SDK_TOOL_FILES = {f"model-tools/{name}": f"shared_operation_core/{name}" for name in TOOL_NAMES}
KIT_BUILD_FILES = ("published_main.cj", APP_CONFIG, "host-inputs.txt")
KIT_FILES = ("README.md", "prototype_macos.py", *KIT_BUILD_FILES)
HOST_FORMAT = "cjgui.prototype-macos-host.v2"
PROJECT_TEMPLATES = {"settings": "settings-form", "assets": "assets-list", "materials": "materials-cards"}
MIN_FREE = 20 * (1 << 30)


def sha(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def files_digest(files):
    return hashlib.sha256(json.dumps(files, separators=(",", ":")).encode()).hexdigest()


def ensure_space(parent, expected):
    if shutil.disk_usage(parent).free - expected < MIN_FREE:
        raise ValueError("预计峰值超过可用空间，需在产出后保留 20 GiB")


def run_tool(*argv, **kwargs):
    return subprocess.run([str(arg) for arg in argv], check=True, **kwargs)


def source_bytes(source):
    if source.is_symlink() or not source.is_file():
        raise ValueError(f"缺少常规输入文件 {source}")
    return source.read_bytes()


def write_file(destination, payload):
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(payload)


def copy_source(source, destination):
    payload = source_bytes(source)
    write_file(destination, payload)
    return hashlib.sha256(payload).hexdigest()


def content_hashes(files):
    return {name: hashlib.sha256(payload).hexdigest() for name, payload in files.items()}


def require_matching_files(expected, actual, description):
    for name in sorted(expected.keys() | actual.keys()):
        if expected.get(name) != actual.get(name):
            raise ValueError(f"{description} {name}")


def kit_sources(kit_names=KIT_BUILD_FILES):
    source_host = KIT / "host" if (KIT / "host").is_dir() else KIT.parent
    kit_files = {name: source_bytes(KIT / name) for name in kit_names}
    host_files = {}
    for name in kit_files["host-inputs.txt"].decode().splitlines():
        relative_path(name)
        if name in host_files:
            raise ValueError(f"配套宿主输入重复 {name}")
        host_files[name] = source_bytes(source_host / name)
    if (KIT / "source-manifest.json").is_file():
        manifest = read_json(KIT / "source-manifest.json")
        require_matching_files(manifest["host_files"], content_hashes(host_files), "配套宿主源码与交付清单不一致")
        require_matching_files({name: manifest["kit_files"].get(name) for name in kit_names},
                               content_hashes(kit_files), "配套文件与交付清单不一致")
    return host_files, kit_files


def rename_exclusive(source, target):
    libc = ctypes.CDLL(None, use_errno=True)
    rename = libc.renamex_np
    rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    if rename(os.fsencode(source), os.fsencode(target), 0x00000004) != 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(target))


def source_kit(args):
    output = args.output.absolute()
    if output.exists() or output.is_symlink():
        raise ValueError(f"配套目标已存在 {output}")
    with tempfile.TemporaryDirectory(prefix=".prototype-kit-", dir=output.parent) as staging:
        root = Path(staging) / output.name
        root.mkdir()
        host_files, kit_files = kit_sources(KIT_FILES)
        for name, payload in host_files.items():
            write_file(root / "host" / name, payload)
        for name, payload in kit_files.items():
            write_file(root / name, payload)
        captured = content_hashes(host_files)
        own_files = content_hashes(kit_files)
        write_json(root / "source-manifest.json", {
            "format": "cjgui.prototype-macos-kit.v1",
            "host_files": captured,
            "kit_files": own_files,
            "source_sha256": files_digest([sorted(captured.items()), sorted(own_files.items())]),
        })
        rename_exclusive(root, output)
    print(output)


def verify_sdk(sdk):
    manifest_path = sdk / "source-manifest.json"
    lock = sdk / "source-lock.json"
    manifest = read_json(manifest_path)
    framework = sdk / "framework/cjgui"
    if (manifest.get("format") != 2 or not (framework / SDK_RUNNER).is_file()
            or sha(lock) != manifest["source_lock"]["sha256"]):
        raise ValueError("SDK 需要同版 macOS runner 和可核对的 format 2 源锁")
    observed = []
    for item in manifest["files"]:
        path = sdk / item["path"]
        digest = sha(path)
        if digest != item["sha256"]:
            raise ValueError(f"SDK 输入 SHA-256 不符 {item['path']}")
        observed.append((item["path"], digest))
    identity = files_digest(observed)
    if identity != manifest["exported_content_sha256"]:
        raise ValueError("SDK 导出整包身份不符")
    reported = {path for path, _ in observed}
    for package in (framework, framework / "shared_operation_core"):
        actual = (p for p in (package / "src").rglob("*.cj") if not p.name.endswith("_test.cj"))
        if any(path.relative_to(sdk).as_posix() not in reported for path in actual):
            raise ValueError("SDK 包含未列入清单的编译输入")
    framework_files = {name.removeprefix("framework/cjgui/"): digest for name, digest in observed
                       if name.startswith("framework/cjgui/")}
    return framework, identity, framework_files


def application_sources(host_files, kit_files):
    files = {name.removeprefix("src/"): payload for name, payload in host_files.items()
             if name.startswith("src/") and name.endswith(".cj")}
    payload = files["main.cj"]
    if payload.count(ORDINARY_ENTRY) != 1:
        raise ValueError("共同宿主源码不含唯一的普通入口委托")
    files["main.cj"] = payload.replace(ORDINARY_ENTRY, b"", 1)
    files["published_main.cj"] = kit_files["published_main.cj"]
    return files


def application_resources(host_files):
    resources = {"model-tools/README.md": host_files["tools/MODEL-TOOLS-README.md"],
                 "model-tools/readback.py": host_files["tools/model-tools-readback.py"]}
    for name, payload in host_files.items():
        if name.startswith("templates/"):
            resources["prototype-" + name] = payload
        elif name.startswith("projects/"):
            _, project, path = name.split("/", 2)
            resources[f"prototype-templates/{PROJECT_TEMPLATES[project]}/{path}"] = payload
    return resources


def application_manifest(application, framework):
    framework_path = json.dumps(str(framework), ensure_ascii=False)
    core_path = json.dumps(str(framework / "shared_operation_core"), ensure_ascii=False)
    # cjpm appends this option to all three package invocations, retaining
    # each package's existing settings, including the framework's OHOS cfg.
    trim = json.dumps("--trimpath " + str(application.parent))
    return f"""[package]
cjc-version = "1.1.3"
name = "cjgui_prototype_host"
version = "0.0.0"
output-type = "executable"
src-dir = "src"
override-compile-option = {trim}
link-option = "-framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -lobjc -headerpad_max_install_names"

[dependencies]
cjgui = {{ path = {framework_path} }}
cjgui_shared_operation_core = {{ path = {core_path} }}

[ffi.c]
cjgui_internal_renderer = {{ path = "./.cjgui/native/lib" }}
cjgui_macos_application_launcher = {{ path = "./.cjgui/native/lib" }}
""".encode("utf-8")


def stage_build(application, framework, sources, config, resources):
    for name, payload in sources.items():
        write_file(application / "src" / name, payload)
    write_file(application / APP_CONFIG, config)
    write_file(application / "cjpm.toml", application_manifest(application, framework))
    for name, payload in resources.items():
        write_file(application / name, payload)
    for name, sdk_name in SDK_TOOL_FILES.items():
        copy_source(framework / sdk_name, application / name)


def resource_hashes(app):
    resources = app / "Contents/Resources"
    return {path.relative_to(resources).as_posix(): hashlib.sha256(source_bytes(path)).hexdigest()
            for folder in ("prototype-templates", "model-tools")
            for path in (resources / folder).rglob("*") if path.is_symlink() or not path.is_dir()}


def verify_app(path):
    run_tool("/usr/bin/codesign", "--verify", "--deep", "--strict", path)


def verify_portable_executable(app, forbidden_paths):
    executable = app / "Contents/MacOS" / EXECUTABLE
    dependencies = run_tool("/usr/bin/otool", "-L", executable, capture_output=True, text=True).stdout
    for dependency in dependencies.splitlines()[1:]:
        name = dependency.strip().split(" (", 1)[0]
        if name.startswith(("/usr/lib/", "/System/Library/")):
            continue
        if name.startswith("@rpath/") and (app / "Contents/Frameworks" / name[7:]).is_file():
            continue
        raise ValueError(f"发布包不含运行依赖 {name}")
    binary = executable.read_bytes()
    if any(path and os.fsencode(path) in binary for path in forbidden_paths):
        raise ValueError("预构建宿主含本地编译路径")


def sdk_build_inputs(framework_files):
    return {name: framework_files[name] for name in (SDK_RUNNER, SDK_CONFIGURATOR, *SDK_TOOL_FILES.values())}


def check_prepared_inputs(work, record, host_files, kit_files, sdk_inputs=None):
    captured = content_hashes(host_files)
    require_matching_files(captured, record["source_files"], "宿主来源变化")
    compiled = content_hashes(application_sources(host_files, kit_files))
    require_matching_files(compiled, record["compiled_application_sources"], "宿主编译输入变化")
    if record["format"] != HOST_FORMAT:
        raise ValueError("已有宿主缺少完整的编译输入记录")
    for name, digest in captured.items():
        if sha(work / "host-source" / name) != digest:
            raise ValueError(f"宿主来源快照不符 {name}")

    recorded_sdk = record["sdk_build_inputs"]
    if sdk_inputs is not None:
        require_matching_files(sdk_inputs, recorded_sdk, "SDK 构建输入变化")
    for name in (SDK_RUNNER, SDK_CONFIGURATOR):
        if sha(work / "runner-inputs" / name) != recorded_sdk[name]:
            raise ValueError(f"SDK runner 输入快照不符 {name}")
    if kit_files[APP_CONFIG] != source_bytes(work / "runner-inputs" / APP_CONFIG):
        raise ValueError(f"作者 runner 配置变化 {APP_CONFIG}")

    provenance_path = work / "build-provenance.json"
    if sha(provenance_path) != record["build_provenance_sha256"]:
        raise ValueError("runner 构建来源记录不符")
    provenance = read_json(provenance_path)
    if (provenance["verified"] is not True or provenance["build_key"] != record["build_key"]
            or provenance["configurator_sha256"] != recorded_sdk[SDK_CONFIGURATOR]):
        raise ValueError("runner 验证记录不符")
    application = Path(provenance["source_application"])
    actual_manifest = Path(provenance["application_manifest"])
    cjpm = work / "compiled-cjpm.toml"
    if (cjpm.read_bytes() != application_manifest(application, application.parent / "framework")
            or sha(cjpm) != provenance["source_files"][str(application / "cjpm.toml")]
            or sha(work / "runner-cjpm.toml") != provenance["generated_manifests"][str(actual_manifest)]):
        raise ValueError("作者或 runner 的 cjpm.toml 构建配置不符")
    for base, table in ((application / "src", provenance["source_files"]),
                        (actual_manifest.parent / "src", provenance["prepared_sources"])):
        prefix = str(base) + "/"
        observed = {name.removeprefix(prefix): digest for name, digest in table.items() if name.startswith(prefix)}
        require_matching_files(compiled, observed, "runner 的实际编译源码不符")

    resources = content_hashes(application_resources(host_files))
    resources.update({name: recorded_sdk[sdk_name] for name, sdk_name in SDK_TOOL_FILES.items()})
    require_matching_files(resources, record["resource_files"], "宿主固定资源变化")
    require_matching_files(resources, resource_hashes(work / AUTHOR_APP), "宿主包内固定资源不符")


def checked_host(work, sdk_identity=None, sdk_inputs=None):
    app = work / AUTHOR_APP
    executable = app / "Contents/MacOS" / EXECUTABLE
    try:
        record = read_json(work / "host-manifest.json")
        if sdk_identity is not None and record["sdk_content_sha256"] != sdk_identity:
            raise ValueError("SDK 内容身份不同")
        host_files, kit_files = kit_sources()
        check_prepared_inputs(work, record, host_files, kit_files, sdk_inputs)
        if sha(executable) != record["host_executable_sha256"]:
            raise ValueError("宿主可执行文件身份不符")
        verify_app(app)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        raise ValueError(f"预构建宿主 {work} 无法用于当前配套（{error}）。"
                         "请选新工作目录运行 prepare --sdk <SDK> --work <新目录>，原工作目录保留。") from error
    return record, app, executable


def prepare(args):
    started = time.monotonic()
    sdk = args.sdk.resolve(strict=True)
    work = args.work.absolute()
    sdk_framework, identity, framework_files = verify_sdk(sdk)
    sdk_inputs = sdk_build_inputs(framework_files)
    if work.exists() or work.is_symlink():
        checked_host(work, identity, sdk_inputs)
        print(json.dumps({"work": str(work), "compiled": False, "sdk_content_sha256": identity}))
        return
    host_files, kit_files = kit_sources()
    sources = application_sources(host_files, kit_files)
    resources = application_resources(host_files)
    ensure_space(work.parent, 2 * (1 << 30))
    # Keep the verified runner receipt specified by --build-log when staging is
    # removed; only the prepared host and necessary input identity are published.
    # A private path without spaces is needed by cjpm 1.1.3 to pass --trimpath.
    # The signed host and source index are published atomically on the caller's
    # chosen volume. The SDK is snapshotted from its exact exported file list.
    build_parent = work.parent.resolve()
    if any(char.isspace() for char in str(build_parent)):
        build_parent = Path("/private/tmp")
        ensure_space(build_parent, 2 * (1 << 30))
    with (tempfile.TemporaryDirectory(prefix="publish-build-", dir=build_parent) as staging,
          tempfile.TemporaryDirectory(prefix="publish-delivery-", dir=work.parent) as output):
        root = Path(staging).resolve()
        delivery = Path(output)
        framework = root / "framework"
        for name, digest in framework_files.items():
            if copy_source(sdk_framework / name, framework / name) != digest:
                raise ValueError(f"SDK 输入在暂存时变化 {name}")
        for name, payload in host_files.items():
            write_file(delivery / "host-source" / name, payload)
        application = root / "build"
        stage_build(application, framework, sources, kit_files[APP_CONFIG], resources)
        env = os.environ.copy()
        env.pop("CJGUI_NATIVE_SOURCE_DIR", None)
        env.pop("CJGUI_NATIVE_CLANG_FLAGS_APPEND", None)
        compilation = time.monotonic()
        command = ["/bin/zsh", framework / SDK_RUNNER, application / APP_CONFIG, "--build-only"]
        if args.build_log:
            with args.build_log.open("xb") as build_log:
                run_tool(*command, env=env, stdout=build_log, stderr=subprocess.STDOUT)
        else:
            run_tool(*command, env=env)
        compile_seconds = time.monotonic() - compilation
        runner_dir = application / ".cjgui/macos-build"
        for name in ("build-provenance.json", "last-verified-link.log"):
            shutil.copyfile(runner_dir / name, delivery / name)
        shutil.copyfile(runner_dir / "application/cjgui-native-link.map", delivery / "cjgui-native-link.map")
        shutil.copyfile(application / "cjpm.toml", delivery / "compiled-cjpm.toml")
        shutil.copyfile(runner_dir / "application/cjpm.toml", delivery / "runner-cjpm.toml")
        copy_source(application / APP_CONFIG, delivery / "runner-inputs" / APP_CONFIG)
        for name in (SDK_RUNNER, SDK_CONFIGURATOR):
            copy_source(framework / name, delivery / "runner-inputs" / name)
        built_app = application / "target/release" / AUTHOR_APP
        # Runtime stack source names are already trimmed by cjc. Strip the
        # Mach-O debug map's N_OSO paths, including toolchain start objects.
        run_tool("/usr/bin/strip", "-S", built_app / "Contents/MacOS" / EXECUTABLE)
        run_tool("/usr/bin/codesign", "--force", "--deep", "--sign", "-", built_app)
        verify_app(built_app)
        verify_portable_executable(built_app, (os.environ.get("HOME"), root, sdk))
        provenance = read_json(delivery / "build-provenance.json")
        record = {
            "format": HOST_FORMAT,
            "sdk_content_sha256": identity,
            "sdk_manifest_sha256": sha(sdk / "source-manifest.json"),
            "sdk_lock_sha256": sha(sdk / "source-lock.json"),
            "source_files": content_hashes(host_files),
            "compiled_application_sources": content_hashes(sources),
            "sdk_build_inputs": sdk_inputs,
            "resource_files": resource_hashes(built_app),
            "entry_selection": "removed only the ordinary one-line main delegate",
            "build_key": provenance["build_key"],
            "build_provenance_sha256": sha(delivery / "build-provenance.json"),
            "native_archives": {Path(name).name: digest for name, digest in provenance["native_libraries"].items()},
            "host_executable_sha256": sha(built_app / "Contents/MacOS" / EXECUTABLE),
            "compile_seconds": round(compile_seconds, 3),
            "prepare_seconds": round(time.monotonic() - started, 3),
        }
        shutil.move(built_app, delivery / AUTHOR_APP)
        check_prepared_inputs(delivery, record, host_files, kit_files, sdk_inputs)
        write_json(delivery / "host-manifest.json", record)
        rename_exclusive(delivery, work)
    print(json.dumps({"work": str(work), "compiled": True, **record}, ensure_ascii=False))


def new_project(args):
    _, _, executable = checked_host(args.work)
    project = args.project.absolute()
    run_tool(executable, "--create-project", project.parent, project.name, args.template)


def run_project(args):
    _, _, executable = checked_host(args.work)
    arguments = ["--project", str(args.project.resolve(strict=True))]
    if not args.collaboration:
        arguments.append("--no-connection")
    os.execv(executable, [str(executable), *arguments])


def relative_path(value):
    if not isinstance(value, str) or "\\" in value or any(ord(char) < 32 for char in value):
        raise ValueError(f"项目路径无效 {value!r}")
    parts = value.split("/")
    if any(not part or part.startswith(".") for part in parts):
        raise ValueError(f"请使用项目内的相对路径 {value!r}")
    return value


def read_project_file(project, name, maximum):
    # Directory-by-directory, then a regular file, all without following links.
    # A file replaced after opening cannot redirect this read.
    parts = relative_path(name).split("/")
    directory = os.open(project, os.O_RDONLY | os.O_DIRECTORY)
    try:
        for component in parts[:-1]:
            child = os.open(component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
            os.close(directory)
            directory = child
        flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
        with os.fdopen(os.open(parts[-1], flags, dir_fd=directory), "rb") as source:
            info = os.fstat(source.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_size > maximum:
                raise ValueError(f"项目输入不是常规文件或超出大小限制 {name}")
            payload = source.read(maximum + 1)
            if len(payload) > maximum:
                raise ValueError(f"项目文件超出大小限制 {name}")
            return payload
    finally:
        os.close(directory)


def decode_project_json(payload):
    def no_duplicate(pairs):
        value = {}
        for key, item in pairs:
            if key in value:
                raise ValueError(f"声明或记录含重复键 {key}")
            value[key] = item
        return value
    return json.loads(payload.decode("utf-8"), object_pairs_hook=no_duplicate)


def reject_machine_paths(value):
    if isinstance(value, str):
        if re.search(r"(?<![\w:/])/(?:Users|Volumes|private|tmp|var/folders|home)/", value):
            raise ValueError("拟发布的声明、记录或界面包含本机绝对路径")
    elif isinstance(value, list):
        for item in value:
            reject_machine_paths(item)
    elif isinstance(value, dict):
        for item in value.values():
            reject_machine_paths(item)


def stage_seed(project, seed, model_tools):
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(model_tools))
    from cjgui_ui_document import parse_ui_document

    declaration = decode_project_json(read_project_file(project, "prototype.json", 1 << 20))
    if not isinstance(declaration, dict) or declaration.get("schema") not in (
            "cjgui.prototype-project.v1", "cgui.prototype-project.v1"):
        raise ValueError("发布入口需要单窗口 v1 原型项目")
    project_id = declaration.get("id")
    if not isinstance(project_id, str) or not project_id:
        raise ValueError("prototype.json 需要稳定 id")

    # The normal loader resolves these inputs from the project root. The
    # release seed contains only those inputs and intentionally starts a fresh
    # host-managed session. It never recursively copies the author's project.
    source_session = relative_path(declaration.get("session") or "session.json")
    declaration = {name: value for name, value in declaration.items() if name in (
        "schema", "id", "title", "view", "theme", "window", "groups", "fields", "records", "actions", "ui", "assets")}
    seed.mkdir()

    def capture(name, maximum):
        name = relative_path(name)
        leaf = name.rsplit("/", 1)[-1].casefold()
        if (name.casefold() in (source_session.casefold(), "session.json", "prototype.json")
                or leaf == "ai-connection.md" or leaf.startswith("session.json.")
                or leaf.endswith(".sock")):
            raise ValueError(f"种子引用了宿主保留或私有文件 {name}")
        existing = seed / name
        if existing.is_file():
            return existing.read_bytes()
        return read_project_file(project, name, maximum)

    def stage_file(name, payload):
        destination = seed / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        with destination.open("xb") as file:
            file.write(payload)

    ui_path = declaration.get("ui") or "ui/main.json"
    ui_bytes = capture(ui_path, 4 << 20)
    doc = parse_ui_document(ui_bytes.decode("utf-8"))
    reject_machine_paths(doc.structure_text)
    stage_file(ui_path, ui_bytes)
    ui_resource_keys = {key for key, _ in doc.requirements.image_resources}
    records = declaration.get("records", {})
    if not isinstance(records, dict):
        raise ValueError("records 需要对象")
    payload = records
    if records.get("file"):
        records_bytes = capture(records["file"], 4 << 20)
        payload = decode_project_json(records_bytes)
        reject_machine_paths(payload)
        stage_file(records["file"], records_bytes)
    if not isinstance(payload, (dict, list)):
        raise ValueError("记录文件需要对象或数组")
    items = payload if isinstance(payload, list) else payload.get("records", payload.get("cards", []))
    if not isinstance(items, list) or any(not isinstance(item, dict) for item in items):
        raise ValueError("记录列表需要对象数组")
    staged_images = set()

    def capture_image(name, required=True):
        name = relative_path(name)
        if name in staged_images:
            return
        try:
            image = capture(name, 128 << 20)
        except FileNotFoundError:
            if required:
                raise
            return
        if not (image.startswith(b"\x89PNG\r\n\x1a\n") or image.startswith(b"\xff\xd8\xff")):
            raise ValueError(f"图片资源必须是 PNG 或 JPEG {name}")
        ensure_space(seed, len(image))
        stage_file(name, image)
        staged_images.add(name)

    assets = declaration.pop("assets", [])
    if not isinstance(assets, list) or any(not isinstance(item, dict) for item in assets):
        raise ValueError("assets 需要对象数组")
    used_assets = [asset for asset in assets if asset.get("key") in ui_resource_keys]
    for asset in used_assets:
        capture_image(asset.get("path"))
    if used_assets:
        declaration["assets"] = used_assets
    if declaration.get("view") == "cards":
        image_property = records.get("imageProperty") or "image"
        fields = declaration.get("fields", [])
        image_field = next((field for field in fields if isinstance(field, dict)
                            and field.get("id") == image_property), None)
        explicit_keys = {asset["key"] for asset in used_assets}
        for index, item in enumerate(items):
            if item.get(image_property):
                key = item.get("id") or f"record-{index}"
                capture_image(item[image_property], required=key in ui_resource_keys - explicit_keys)
            if image_field:
                value = item.get(image_field.get("sourceField") or image_property, image_field.get("value"))
                if value:
                    capture_image(value, required=False)
    reject_machine_paths(declaration)

    write_json(seed / "prototype.json", declaration)
    return project_id, doc.structure_sha256


def publish(args):
    started = time.monotonic()
    record, host, executable = checked_host(args.work)
    output = args.output.absolute()
    if output.suffix != ".app" or output.stem.startswith("."):
        raise ValueError("发布目标需要以 .app 结尾")
    if output.exists() or output.is_symlink():
        raise ValueError(f"发布目标已存在，原应用保留 {output}")
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*(?:\.[a-z0-9][a-z0-9-]*)+", args.bundle_id):
        raise ValueError("--bundle-id 需要稳定的小写反向 DNS 标识，如 org.example.inspection")
    display_name = args.display_name or output.stem
    if not display_name.strip() or "/" in display_name or any(ord(char) < 32 for char in display_name):
        raise ValueError("应用显示名称无效")
    project = args.project.resolve(strict=True)
    if output.is_relative_to(project):
        raise ValueError("请选择项目目录之外的发布目标")
    ensure_space(output.parent, 1 << 30)
    with tempfile.TemporaryDirectory(prefix=".prototype-publish-", dir=output.parent) as directory:
        staged_app = Path(directory) / output.name
        shutil.copytree(host, staged_app, symlinks=True)
        contents = staged_app / "Contents"
        resources = contents / "Resources"
        shutil.rmtree(resources / "prototype-templates")
        published = resources / "published-project"
        published.mkdir()
        seed = published / "seed"
        project_id, digest = stage_seed(project, seed, resources / "model-tools")
        run_tool(executable, "--validate-publication", seed)
        write_json(published / "manifest.json", {"format": "cjgui.prototype-published-project.v1",
                   "bundle_id": args.bundle_id, "project_id": project_id})
        plist_path = contents / "Info.plist"
        plist = plistlib.loads(plist_path.read_bytes())
        plist.update(CFBundleIdentifier=args.bundle_id, CFBundleName=display_name, CFBundleDisplayName=display_name)
        plist_path.write_bytes(plistlib.dumps(plist))
        run_tool("/usr/bin/codesign", "--force", "--deep", "--sign", "-", staged_app)
        verify_app(staged_app)
        receipt = {"app": str(output), "bundle_id": args.bundle_id, "project_id": project_id,
                   "sdk_content_sha256": record["sdk_content_sha256"], "compiled": False,
                   "host_executable_sha256": record["host_executable_sha256"],
                   "executable_sha256": sha(contents / "MacOS" / EXECUTABLE),
                   "ui_structure_sha256": digest,
                   "seed_files": {path.relative_to(seed).as_posix(): sha(path)
                                  for path in sorted(seed.rglob("*")) if path.is_file()},
                   "seconds": round(time.monotonic() - started, 3)}
        rename_exclusive(staged_app, output)
    print(json.dumps(receipt, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    kit = commands.add_parser("source-kit", help="冻结可在仓库外使用的配套源码")
    kit.add_argument("--output", required=True, type=Path)
    kit.set_defaults(handler=source_kit)
    preparation = commands.add_parser("prepare", help="用选择的 SDK 预构建一次普通宿主")
    preparation.add_argument("--sdk", required=True, type=Path)
    preparation.add_argument("--work", required=True, type=Path)
    preparation.add_argument("--build-log", type=Path)
    preparation.set_defaults(handler=prepare)
    new = commands.add_parser("new", help="用公开模板建原型项目")
    new.add_argument("--work", required=True, type=Path)
    new.add_argument("--project", required=True, type=Path)
    new.add_argument("--template", choices=("blank-list", "blank-form", "settings-form", "assets-list",
                                            "materials-cards"), default="blank-list")
    new.set_defaults(handler=new_project)
    run = commands.add_parser("run", help="用预构建宿主打开作者项目")
    run.add_argument("--work", required=True, type=Path)
    run.add_argument("--project", required=True, type=Path)
    run.add_argument("--collaboration", action="store_true")
    run.set_defaults(handler=run_project)
    release = commands.add_parser("publish", help="将已保存的 v1 项目发布为具名 .app")
    release.add_argument("--work", required=True, type=Path)
    release.add_argument("--project", required=True, type=Path)
    release.add_argument("--bundle-id", required=True)
    release.add_argument("--output", required=True, type=Path)
    release.add_argument("--display-name")
    release.set_defaults(handler=publish)
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.exit(2, "此配套入口运行在 macOS。\n")
    try:
        args.handler(args)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(2, f"prototype-macos: {error}\n")


if __name__ == "__main__":
    main()
