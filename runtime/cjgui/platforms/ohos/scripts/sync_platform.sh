#!/usr/bin/env bash
# 把框架拥有的鸿蒙平台源码同步进一个消费方（lab）模块。
#
# 框架是唯一写入者：核心快照、共享 ABI 头、宿主/桥/渲染器与 CMakeLists 都
# 从 runtime/cjgui/platforms/ohos 复制；lab 只消费，不再自带实现副本。
#
# 用法： bash sync_platform.sh <LAB_ROOT>
#   LAB_ROOT 默认 <repo>/labs/ohos_cjgui_app
#
# 删除范围仅限 lab 内的生成目录（核心/应用/宿主副本），用于避免快照换代后
# 残留旧文件造成混合版本。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLATFORM="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$PLATFORM/../../../.." && pwd)"
LAB="${1:-$REPO_ROOT/labs/ohos_cjgui_app}"
MODULE="$LAB/entry"
SNAPSHOT="$PLATFORM/snapshot"
# 核心来源 profile（2026-10-27）：
#   snapshot（默认）= 既有分叉快照，仍可用于回退 HAP；
#   main           = 冻结的主树共同核心 + 窄适配宿主，目标为同源 HAP。
# 两个 profile 的头文件与宿主源码成对选择，不允许交叉混用。
CORE_PROFILE="${CJGUI_CORE_PROFILE:-snapshot}"
case "$CORE_PROFILE" in
  main|snapshot) ;;
  *) echo "未知核心 profile: ${CORE_PROFILE}（只接受 main/snapshot）" >&2; exit 1 ;;
esac
if [ "$CORE_PROFILE" = "main" ]; then
  CORE_SRC="$PLATFORM/main_core/src"
  CORE_HEADER="$PLATFORM/main_core/cjgui_internal_renderer.h"
  SHARED_CORE_DEFAULT="$PLATFORM/main_core/shared_operation_core/src"
  HOST="$PLATFORM/host_main"
  if ! (cd "$PLATFORM/main_core" && shasum -a 256 -c MANIFEST.sha256 > /dev/null 2>&1); then
    echo "冻结主树核心清单校验失败: $PLATFORM/main_core/MANIFEST.sha256（拒绝同步漂移源码）" >&2
    exit 1
  fi
else
  CORE_SRC="$SNAPSHOT/src"
  CORE_HEADER="$SNAPSHOT/cjgui_internal_renderer.h"
  SHARED_CORE_DEFAULT="$SNAPSHOT/shared_operation_core/src"
  HOST="$PLATFORM/host"
fi

[ -d "$MODULE" ] || { echo "缺少消费方模块: $MODULE"; exit 1; }
[ -f "$PLATFORM/FINGERPRINT.txt" ] || { echo "缺少平台指纹: $PLATFORM/FINGERPRINT.txt"; exit 1; }
if [ -n "${CJGUI_FROZEN_INPUT_MANIFEST:-}" ]; then
  python3 "$HERE/source_inputs.py" --verify-frozen-inputs "$CJGUI_FROZEN_INPUT_MANIFEST"
fi
FINGERPRINT="$(cat "$PLATFORM/FINGERPRINT.txt")"
SHORT="${FINGERPRINT:0:12}"

# 0) ABI 镜像门（r10 复核要求）：C 头与仓颉镜像的 Node/Event 布局必须一致，
#    错配组合不得发布给消费者。原生拷贝按完整 C 结构进行，镜像缺字段/乱序
#    会让 acceptedBindingEpoch 等通道读到 garbage；这里在复制前阻断。
if ! ABI_OUT="$(python3 "$HERE/test_event_abi_mirror.py" 2>&1)"; then
  echo "ABI 镜像检查失败（C 头/仓颉镜像不一致，拒绝同步错配组合）:" >&2
  echo "$ABI_OUT" >&2
  exit 1
fi

# 1) 核心包 + 共享操作核心（来自快照）
#    用 rsync 镜像而不是「先 rm -rf 再复制」：只删除真正多出来的文件，
#    既避免误删范围过大，也不会在构建中途把整个源码树清空。
mkdir -p "$MODULE/cjgui/src" "$MODULE/shared_operation_core/src"
rsync -a --delete --exclude 'target' --exclude 'build' "$CORE_SRC/" "$MODULE/cjgui/src/"
# 共享操作核心：本模块以主树 runtime/cjgui/shared_operation_core 为共同实现。
# 旧 snapshot/shared_operation_core 只是冻结前的实验基线，不再作为构建来源；
# 漂移拒绝：同步后共同模块必须带 owner 写入门等共同标记，否则具名失败，
# 绝不静默退回旧快照。可用 CJGUI_SHARED_CORE_SRC 显式绑定其它来源。
SHARED_CORE_SRC="${CJGUI_SHARED_CORE_SRC:-$SHARED_CORE_DEFAULT}"
[ -f "$SHARED_CORE_SRC/shared_operation_contract.cj" ] || { echo "共享操作核心来源缺失: $SHARED_CORE_SRC" >&2; exit 1; }
rsync -a --delete --exclude 'target' --exclude 'build' "$SHARED_CORE_SRC/" "$MODULE/shared_operation_core/src/"
if [ -n "${CJGUI_FROZEN_INPUT_MANIFEST:-}" ]; then
  python3 "$HERE/source_inputs.py" --verify-frozen-inputs "$CJGUI_FROZEN_INPUT_MANIFEST" \
    "$SHARED_CORE_SRC" "$MODULE/shared_operation_core/src"
fi
for marker in CjguiSharedOperationOwnerWriteAdmission CjguiSharedOperationOwnerWriteGate; do
  grep -q "$marker" "$MODULE/shared_operation_core/src/shared_operation_contract.cj" || {
    echo "共享操作核心漂移: 同步结果缺 ${marker}（来源 ${SHARED_CORE_SRC}）" >&2; exit 1; }
done
echo "  共享操作核心来源: $SHARED_CORE_SRC"

# 2) 宿主/桥/渲染器 + CMakeLists（框架拥有）
#    --delete：cpp/ 只承载框架拥有的文件，快照换代后旧文件必须消失，
#    否则会出现混合版本（旧 ohos_renderer.cpp 与新桥同时编译）。
mkdir -p "$MODULE/src/main/cpp"
rsync -a --delete --exclude '*.o' --exclude '*.a' "$HOST/" "$MODULE/src/main/cpp/"

# 2b) 框架身份清单（2026-11-09）：让消费方目录里的核心副本可被 cjgui-app-dev 的
#     identify.py 识别为「reported」而不是 unknown。清单只描述真实复制进来的文件
#     （路径相对 entry/cjgui），不含任何凭据或构建产物。
python3 - "$MODULE/cjgui" "$CORE_PROFILE" "$PLATFORM" <<'PY'
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
profile = sys.argv[2]
platform = pathlib.Path(sys.argv[3])
files = []
for path in sorted(root.rglob('*.cj')):
    rel = path.relative_to(root).as_posix()
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    files.append({'path': rel, 'sha256': digest, 'source_sha256': digest})
content = hashlib.sha256(json.dumps([(f['path'], f['sha256']) for f in files], separators=(',', ':')).encode()).hexdigest()
core_manifest = platform / 'main_core' / 'MANIFEST.sha256'
manifest = {
    'format': 2,
    'profile': f'ohos-{profile}',
    'source_origin': 'runtime/cjgui common core synced into a HarmonyOS consumer module',
    'production_package_sources': len(files),
    'source_content_sha256': content,
    'exported_content_sha256': content,
    'delivery_closure': {'inputs': len(files), 'categories': {'cjgui': len(files)},
                          'closure_sha256': content},
    'source_lock': {'mode': 'synced', 'sha256': '', 'inputs': 0},
    'source_drift': [],
    'core_manifest_sha256': hashlib.sha256(core_manifest.read_bytes()).hexdigest() if core_manifest.is_file() else '',
    'files': files,
}
(root / 'source-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
print(f"  框架身份清单: {len(files)} 个源文件，content={content[:12]}…")
PY

# 3) 共享 ABI 头（快照是权威副本）
cp "$CORE_HEADER" "$MODULE/src/main/cpp/cjgui_internal_renderer.h"

# 4b) 让增量构建真的看到同步内容（2026-11-10 实测）。
#     rsync -a 保留源文件 mtime，hvigor 按 mtime 判定增量，于是「刚同步完的 cpp 头/宿主」
#     会被判 UP-TO-DATE，构建 2s 结束、HAP 里仍是旧代码（本轮两次踩中）。框架是这些文件
#     的唯一写入者，同步后统一把 mtime 提到当前时间即可；只动框架拥有的文件。
if [ -d "$MODULE/src/main/cpp" ]; then
  find "$MODULE/src/main/cpp" -maxdepth 1 -type f \( -name '*.cpp' -o -name '*.h' \) -exec touch {} +
fi

# 4) 生成 ohos 目标的包清单（去 darwin 框架、补 ohos 目标段）
cat > "$MODULE/cjgui/cjpm.toml" <<'TOML'
[package]
  cjc-version = "1.1.3"
  compile-option = "--dy-std -O2 --cfg=\"cjgui_ohos_slider_capture=on\""
  description = "CJGUI core (ohos ${CORE_PROFILE})"
  name = "cjgui"
  output-type = "static"
  src-dir = "./src"
  target-dir = ""
  version = "1.0.0"

[dependencies]
  cjgui_shared_operation_core = { path = "../shared_operation_core" }

[profile]
  [profile.build]
    incremental = true
    lto = ""
  [profile.customized-option]
    debug = "-g -Woff all -Won apilevel-check"
    release = "--fast-math -O2 -s -Woff all -Won apilevel-check"
  [profile.test]

[target.aarch64-linux-ohos]
  compile-option = "-B \"${DEVECO_CANGJIE_HOME}/build-tools/third_party/llvm/bin\" -B \"${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/llvm/lib/clang/15.0.4/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/llvm/lib/aarch64-linux-ohos\" --sysroot \"${DEVECO_OH_NATIVE_HOME}/sysroot\""
[target.aarch64-linux-ohos.bin-dependencies]
  path-option = ["${AARCH64_LIBS}", "${AARCH64_MACRO_LIBS}", "${AARCH64_KIT_LIBS}"]
  package-option = {}
TOML

cat > "$MODULE/shared_operation_core/cjpm.toml" <<'TOML'
[package]
  cjc-version = "1.1.3"
  name = "cjgui_shared_operation_core"
  version = "0.0.0"
  output-type = "static"
  src-dir = "src"

[target.aarch64-linux-ohos]
  compile-option = "-B \"${DEVECO_CANGJIE_HOME}/build-tools/third_party/llvm/bin\" -B \"${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/llvm/lib/clang/15.0.4/lib/aarch64-linux-ohos\" -L \"${DEVECO_OH_NATIVE_HOME}/llvm/lib/aarch64-linux-ohos\" --sysroot \"${DEVECO_OH_NATIVE_HOME}/sysroot\""
[target.aarch64-linux-ohos.bin-dependencies]
  path-option = ["${AARCH64_LIBS}", "${AARCH64_MACRO_LIBS}", "${AARCH64_KIT_LIBS}"]
  package-option = {}
TOML

# 5) 共享应用（runtime/cjgui/examples 是唯一来源，macOS 与鸿蒙同源）
# E.3：应用源码目录可由公共入口参数化（CJGUI_APP_SRC），默认仍是共享示例。
# 第六次复核第 5 项：目录名与仓颉包名同步参数化（CJGUI_APP_DIR_NAME /
# CJGUI_APP_PKG_NAME）——独立消费者不再被写死为设置计数示例的私有包名；
# 默认值保持原状，既有构建不受影响。
APP_SRC="${CJGUI_APP_SRC:-$REPO_ROOT/runtime/cjgui/examples/settings_counter_application/src}"
APP_DIR_NAME="${CJGUI_APP_DIR_NAME:-settings_counter_application}"
APP_PKG_NAME="${CJGUI_APP_PKG_NAME:-cjgui_settings_counter_application}"
# 消费方自持业务包（2026-11-09）：`entry/cjgui_consumer.business` 声明
# app_dir/app_package 时，业务源码就是项目自己的，框架不再从示例覆盖它——
# 只按声明生成包的 cjpm.toml。没有该文件时保持旧行为（同步共享示例）。
APP_OWNED=0
BUSINESS_DECL="$MODULE/cjgui_consumer.business"
if [ -f "$BUSINESS_DECL" ]; then
  DECLARED_DIR="$(sed -n 's/^[[:space:]]*app_dir[[:space:]]*=[[:space:]]*//p' "$BUSINESS_DECL" | tail -1 | tr -d '[:space:]')"
  DECLARED_PKG="$(sed -n 's/^[[:space:]]*app_package[[:space:]]*=[[:space:]]*//p' "$BUSINESS_DECL" | tail -1 | tr -d '[:space:]')"
  if [ -n "$DECLARED_DIR" ] && [ -n "$DECLARED_PKG" ] && [ -d "$MODULE/$DECLARED_DIR/src" ]; then
    APP_DIR_NAME="$DECLARED_DIR"
    APP_PKG_NAME="$DECLARED_PKG"
    APP_SRC="$MODULE/$APP_DIR_NAME/src"
    APP_OWNED=1
  else
    echo "消费方业务声明无效（缺目录或包名）: $BUSINESS_DECL" >&2
    exit 1
  fi
fi
[ -d "$APP_SRC" ] || { echo "缺少应用源码: $APP_SRC"; exit 1; }
mkdir -p "$MODULE/$APP_DIR_NAME/src"
# Cangjie unit tests live beside the application source for local `cjpm test`.
# They are not part of either normal HarmonyOS consumer's runtime package.
if [ "$APP_OWNED" = "1" ]; then
  # 项目自持业务源码：不做镜像（框架不覆盖消费方代码），只生成清单。
  echo "  业务包（项目自持）: ${APP_DIR_NAME}（包 ${APP_PKG_NAME}）"
else
  rsync -a --delete --exclude 'target' --exclude 'build' --exclude '*_test.cj' \
    "$APP_SRC/" "$MODULE/$APP_DIR_NAME/src/"
fi
# 消费方附加依赖（CJGUI_APP_EXTRA_DEPS）：独立产品把共享包（document/session/
# 服务/表面）作为同一应用模块的依赖，而框架生成的清单只含 cjgui/共享核心。
# 由环境变量注入而不是「生成后再由产品脚本打补丁」：这样框架入口每次重新
# 同步都不会把消费方的依赖清单覆盖掉（旧做法补丁在二次 sync 后丢失）。
# 取值是多行 TOML 依赖行，缩进与路径由消费方负责，框架只原样写入。
APP_EXTRA_DEPS="${CJGUI_APP_EXTRA_DEPS:-}"
# 业务源码若 import 平台传输包（cjgui_ohos_transport，外观/日志等公开 API 在它里面），
# 依赖必须出现在清单里；否则 cjpm 直接报 "imports package ... but it is not added as a
# dependency"，**新工程建项后第一次构建就失败**（2026-11-10 用 p 候选冷建实测踩中）。
# 这里按源码自动补齐：消费方不必记得传 CJGUI_APP_EXTRA_DEPS，传入的同名依赖也不会重复。
if grep -rqs "import cjgui_ohos_transport" "$MODULE/$APP_DIR_NAME/src"; then
  case "$APP_EXTRA_DEPS" in
    *cjgui_ohos_transport*) : ;;
    *) APP_EXTRA_DEPS="${APP_EXTRA_DEPS}
  cjgui_ohos_transport = { path = \"../ohos_transport\" }" ;;
  esac
fi
cat > "$MODULE/$APP_DIR_NAME/cjpm.toml" <<TOML
[package]
  cjc-version = "1.1.3"
  name = "${APP_PKG_NAME}"
  version = "0.0.0"
  output-type = "static"
  src-dir = "src"

[dependencies]
  cjgui = { path = "../cjgui" }
  cjgui_shared_operation_core = { path = "../shared_operation_core" }
${APP_EXTRA_DEPS}
[target.aarch64-linux-ohos]
  compile-option = "-B \"\${DEVECO_CANGJIE_HOME}/build-tools/third_party/llvm/bin\" -B \"\${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"\${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\" -L \"\${DEVECO_OH_NATIVE_HOME}/llvm/lib/clang/15.0.4/lib/aarch64-linux-ohos\" -L \"\${DEVECO_OH_NATIVE_HOME}/llvm/lib/aarch64-linux-ohos\" --sysroot \"\${DEVECO_OH_NATIVE_HOME}/sysroot\""
[target.aarch64-linux-ohos.bin-dependencies]
  path-option = ["\${AARCH64_LIBS}", "\${AARCH64_MACRO_LIBS}", "\${AARCH64_KIT_LIBS}"]
  package-option = {}
TOML

# 5) 可选传输桥（框架拥有；消费方只声明依赖，不自带实现副本）
#
#   transport/src/    生产实现（总是同步）
#   transport/verify/ 验证接缝源码。它**总是**同步进 src-dir，但所有声明都由条件编译
#     `@When[cjgui_transport_verify == "on"]` 门控；下面生成的 cjpm.toml 决定该 cfg
#     的字面值。普通产物编入的是**空文件**，@C 符号不存在 → 宿主桥 dlsym 取不到 →
#     永不注册。这就是 B1 要求的「普通 HAP 不编入该能力」。
TRANSPORT="$PLATFORM/transport"
if [ -d "$TRANSPORT/src" ]; then
  mkdir -p "$MODULE/ohos_transport/src"
  rsync -a --delete --exclude 'target' --exclude 'build' "$TRANSPORT/src/" "$MODULE/ohos_transport/src/"
  VERIFY_CFG="off"
  VERIFY_STATE="not-compiled"
  if [ "${CJGUI_TRANSPORT_VERIFY:-0}" = "1" ]; then
    VERIFY_CFG="on"
    VERIFY_STATE="compiled"
  fi
  if [ -d "$TRANSPORT/verify" ]; then
    rsync -a --exclude 'target' --exclude 'build' "$TRANSPORT/verify/" "$MODULE/ohos_transport/src/"
  fi
  cat > "$MODULE/ohos_transport/cjpm.toml" <<TOML
[package]
  cjc-version = "1.1.3"
  compile-option = "--dy-std -Woff unused --cfg=\\"cjgui_transport_verify=${VERIFY_CFG}\\""
  name = "cjgui_ohos_transport"
  version = "0.0.0"
  output-type = "static"
  src-dir = "src"

[dependencies]
  cjgui = { path = "../cjgui" }

[target.aarch64-linux-ohos]
  compile-option = "-B \\"\${DEVECO_CANGJIE_HOME}/build-tools/third_party/llvm/bin\\" -B \\"\${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\\" -L \\"\${DEVECO_OH_NATIVE_HOME}/sysroot/usr/lib/aarch64-linux-ohos\\" -L \\"\${DEVECO_OH_NATIVE_HOME}/llvm/lib/clang/15.0.4/lib/aarch64-linux-ohos\\" -L \\"\${DEVECO_OH_NATIVE_HOME}/llvm/lib/aarch64-linux-ohos\\" --sysroot \\"\${DEVECO_OH_NATIVE_HOME}/sysroot\\""
  link-option = "-lhilog_ndk.z"
[target.aarch64-linux-ohos.bin-dependencies]
  path-option = ["\${AARCH64_LIBS}", "\${AARCH64_MACRO_LIBS}", "\${AARCH64_KIT_LIBS}"]
  package-option = {}
TOML
  # C：公共文字代理模板（框架拥有 → 消费工程 ets 目录）
  mkdir -p "$MODULE/src/main/ets/proxy"
  rsync -a --exclude 'target' --exclude 'build' "$PLATFORM/arkts/" "$MODULE/src/main/ets/proxy/"

  echo "  传输桥: 已同步（验证接缝 ${VERIFY_STATE}: cjgui_transport_verify=${VERIFY_CFG}）"
  echo "cjgui_transport_verify=${VERIFY_CFG}" > "$MODULE/ohos_transport/.verify_variant"
fi

# 6) 记录参与编译的源清单（与平台指纹一起构成冻结输入证据）
#    只保留当前指纹的清单：多份共存会让人误以为旧指纹也是有效输入。
find "$MODULE" -maxdepth 1 -name 'cjgui_sync_*.manifest' ! -name "cjgui_sync_$SHORT.manifest" -delete 2>/dev/null || true
{
  echo "platform_fingerprint=$FINGERPRINT"
  echo "synced_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "core_profile=$CORE_PROFILE"
  echo "core_source=$CORE_SRC"
  echo "host_source=$HOST"
  echo "core_header=$CORE_HEADER"
  if [ "$CORE_PROFILE" = "main" ]; then
    echo "core_manifest=$PLATFORM/main_core/MANIFEST.sha256"
    echo "core_manifest_sha256=$(shasum -a 256 "$PLATFORM/main_core/MANIFEST.sha256" | awk '{print $1}')"
    echo "core_source_revision=$(head -1 "$PLATFORM/main_core/SOURCE_REVISION.txt")"
  else
    echo "core_manifest=none"
    echo "core_manifest_sha256=none"
    echo "core_source_revision=none"
  fi
  find "$MODULE/cjgui/src" "$MODULE/shared_operation_core/src" "$MODULE/$APP_DIR_NAME/src" \
    "$MODULE/src/main/cpp" "$MODULE/ohos_transport/src" -type f | sort | while read -r f; do
    shasum -a 256 "$f"
  done
} > "$MODULE/cjgui_sync_$SHORT.manifest"

echo "同步完成（平台指纹: ${FINGERPRINT}；核心 profile: ${CORE_PROFILE}）"
echo "  lab=$LAB"
echo "  核心 .cj: $(find "$MODULE/cjgui" "$MODULE/shared_operation_core" -name '*.cj' | grep -v _test.cj | wc -l | tr -d ' ')  宿主源码: $(ls "$MODULE/src/main/cpp"/*.cpp "$MODULE/src/main/cpp"/*.c 2>/dev/null | wc -l | tr -d ' ')"
