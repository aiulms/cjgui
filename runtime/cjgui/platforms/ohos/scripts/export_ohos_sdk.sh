#!/usr/bin/env bash
# 导出一份可搬移的 CJGUI 鸿蒙 SDK（框架源码 + 平台桥 + 模板 + 工具 + 技能）。
#
# 用法：bash export_ohos_sdk.sh <DEST_DIR> [--version <tag>] [--core-from <SDK_ROOT> [--accessibility-from <ETS_FILE>]]
# 输出子目录 cjgui-ohos-sdk-<tag> 必须尚不存在。
#
# 产物布局刻意与仓库同构（`runtime/cjgui/...`），这样仓库里的每个生产脚本
# （sync_platform / build_and_run / freeze / 闭包校验 / 技能的 identify）在 SDK
# 里不用改相对路径就能工作；SDK 不是"专门给验收用的私有路线"。
#
# 不携带：target/build/node_modules/__pycache__、evidence（历史证据）、
# consultations、artifacts（历史导出）、.git。签名凭据从不进入 SDK。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PLATFORM="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$PLATFORM/../../../.." && pwd)"

DEST="${1:-}"
[ -n "$DEST" ] || {
  echo "用法: bash export_ohos_sdk.sh <DEST_DIR> [--version <tag>] [--core-from <SDK_ROOT> [--accessibility-from <ETS_FILE>]]" >&2
  exit 2
}
shift || true
TAG=""
CORE_FROM=""
ACCESSIBILITY_FROM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) TAG="${2:?--version 需要值}"; shift ;;
    --core-from) CORE_FROM="${2:?--core-from 需要已导出 SDK 根}"; shift ;;
    --accessibility-from) ACCESSIBILITY_FROM="${2:?--accessibility-from 需要 ArkTS 源文件}"; shift ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
  shift
done
# --core-from <已导出SDK根>：核心闭包（src/shared_operation_core/native 头/cjpm.toml+lock/
# main_core/snapshot/host/host_main/arkts/transport/FINGERPRINT）按字节取自该冻结分发，
# 活跃树只贡献维护增量（示例/技能/scripts/templates/工具），使「明确冻结输入+本次维护增量」
# 成为导出入口的可复现参数，不再依赖导出后手工覆盖。默认（不传）保持从活跃树导出的旧路线。
# --accessibility-from 只替换冻结闭包中的无障碍投影文件；其余平台桥仍来自 CORE_FROM。
if [ -n "$CORE_FROM" ]; then
  [ -f "$CORE_FROM/runtime/cjgui/platforms/ohos/main_core/MANIFEST.sha256" ] || {
    echo "--core-from 不是已导出 SDK 根（缺 main_core/MANIFEST.sha256）: $CORE_FROM" >&2; exit 2; }
  CORE_FROM="$(cd "$CORE_FROM" && pwd -P)"
fi

# 核心闭包来源（--core-from=冻结分发；默认=活跃树）。指纹/核心清单/条数等
# 版本元数据一律从**实际打包的核心源**读取——否则 VERSION/README 会声明与
# 打包内容不一致的身份（第 92 轮复核指认）。
if [ -n "$CORE_FROM" ]; then
  CORE_TREE="$CORE_FROM/runtime/cjgui"
  CORE_PLATFORM="$CORE_FROM/runtime/cjgui/platforms/ohos"
else
  CORE_TREE="$REPO_ROOT/runtime/cjgui"
  CORE_PLATFORM="$PLATFORM"
fi
ACCESSIBILITY_PATH="runtime/cjgui/platforms/ohos/arkts/cjgui-accessibility.ets"
if [ -n "$ACCESSIBILITY_FROM" ]; then
  if [ -z "$CORE_FROM" ] || [ ! -f "$CORE_FROM/MANIFEST.sha256" ] ||
     [ -L "$CORE_PLATFORM/arkts" ] || [ -L "$CORE_FROM/$ACCESSIBILITY_PATH" ] ||
     [ ! -f "$CORE_FROM/$ACCESSIBILITY_PATH" ] ||
     [ ! -f "$ACCESSIBILITY_FROM" ] || [ -L "$ACCESSIBILITY_FROM" ]; then
    echo "--accessibility-from 需要带清单及常规无障碍源文件的 --core-from SDK，以及常规 ArkTS 源文件" >&2
    exit 2
  fi
  ACCESSIBILITY_FROM="$(cd "$(dirname "$ACCESSIBILITY_FROM")" && pwd -P)/$(basename "$ACCESSIBILITY_FROM")"
  ACCESSIBILITY_SHA="$(shasum -a 256 < "$ACCESSIBILITY_FROM" | awk '{print $1}')"
  BASE_MANIFEST_SHA="$(shasum -a 256 < "$CORE_FROM/MANIFEST.sha256" | awk '{print $1}')"
fi
FINGERPRINT="$(cat "$CORE_PLATFORM/FINGERPRINT.txt" 2>/dev/null | tr -d '[:space:]')"
SHORT="${FINGERPRINT:0:12}"
[ -n "$TAG" ] || TAG="$(date -u +%Y%m%d)-$(cd "$REPO_ROOT" && git rev-parse --short HEAD 2>/dev/null || echo local)"
SDK_NAME="cjgui-ohos-sdk-$TAG"
SDK="$DEST/$SDK_NAME"
CORE_SHA="$(shasum -a 256 "$CORE_PLATFORM/main_core/MANIFEST.sha256" | awk '{print $1}')"

mkdir -p "$DEST"
# 独占创建候选目录，已有文件或另一导出占用时停止在复制前。
if ! mkdir "$SDK"; then
  echo "SDK 目标必须是可创建的新目录: $SDK" >&2
  exit 2
fi
echo "== SDK: $SDK =="
echo "   平台指纹 $SHORT / 核心清单 $CORE_SHA"

# 1) 框架源码（共同核心 + 原生头 + 共享操作核心 + 示例 + 技能）
mkdir -p "$SDK/runtime/cjgui" "$SDK/runtime/cjgui/platforms/ohos"
rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' \
  "$CORE_TREE/src" "$SDK/runtime/cjgui/"
# 只带鸿蒙侧实际需要的原生契约头：macOS/Windows 宿主源码与测试固件不进本 SDK。
mkdir -p "$SDK/runtime/cjgui/native"
cp "$CORE_TREE/native/cjgui_internal_renderer.h" "$SDK/runtime/cjgui/native/"
rsync -a --exclude 'target' --exclude 'target.*' --exclude '__pycache__' \
  "$CORE_TREE/shared_operation_core" "$SDK/runtime/cjgui/"
# 示例只带共享业务示例（sync 的默认业务来源）；其他示例的构建产物与历史夹具不进 SDK。
rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' --exclude '.cjgui' \
  "$REPO_ROOT/runtime/cjgui/examples/settings_counter_application" "$SDK/runtime/cjgui/examples/"
rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' --exclude '.cjgui' \
  "$REPO_ROOT/runtime/cjgui/examples/load_app_application" "$SDK/runtime/cjgui/examples/"
rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' --exclude '.cjgui' \
  "$REPO_ROOT/runtime/cjgui/examples/prototype_host_app" "$SDK/runtime/cjgui/examples/"
rsync -a --exclude '__pycache__' "$REPO_ROOT/runtime/cjgui/skills" "$SDK/runtime/cjgui/"
cp "$CORE_TREE/cjpm.toml" "$CORE_TREE/cjpm.lock" "$SDK/runtime/cjgui/" 2>/dev/null || true

# 2) 平台桥、宿主、传输、冻结核心、快照回退（核心闭包，随 CORE_TREE）+ 生产脚本与模板（维护增量，随活跃树）
for part in host_main host arkts transport main_core snapshot; do
  [ -d "$CORE_PLATFORM/$part" ] || continue
  rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' \
    --exclude '*.o' --exclude '*.a' \
    "$CORE_PLATFORM/$part" "$SDK/runtime/cjgui/platforms/ohos/"
done
if [ -n "$ACCESSIBILITY_FROM" ]; then
  cp "$ACCESSIBILITY_FROM" "$SDK/$ACCESSIBILITY_PATH"
  if [ "$(shasum -a 256 < "$SDK/$ACCESSIBILITY_PATH" | awk '{print $1}')" != "$ACCESSIBILITY_SHA" ]; then
    echo "无障碍投影源文件在装配过程中变化: $ACCESSIBILITY_FROM" >&2
    exit 2
  fi
fi
for part in scripts templates; do
  [ -d "$PLATFORM/$part" ] || continue
  rsync -a --exclude 'target' --exclude 'target.*' --exclude 'build' --exclude 'build-script-cache' --exclude '__pycache__' \
    --exclude '*.o' --exclude '*.a' \
    "$PLATFORM/$part" "$SDK/runtime/cjgui/platforms/ohos/"
done
cp "$CORE_PLATFORM/FINGERPRINT.txt" "$SDK/runtime/cjgui/platforms/ohos/"
cp "$PLATFORM/README.md" "$SDK/runtime/cjgui/platforms/ohos/"
# 冻结核心的来源身份（不是历史证据）
cp "$CORE_PLATFORM/main_core/SOURCE_REVISION.txt" "$SDK/runtime/cjgui/platforms/ohos/main_core/" 2>/dev/null || true

# 3) 工具入口（建项 + 构建 + 运行）
mkdir -p "$SDK/tools"
cat > "$SDK/tools/create-ohos-application.sh" <<'CREATOR'
#!/usr/bin/env bash
set -euo pipefail
SDK_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$SDK_ROOT/runtime/cjgui/platforms/ohos/scripts/create_ohos_application.sh" "$@"
CREATOR
chmod +x "$SDK/tools/create-ohos-application.sh"
cat > "$SDK/tools/build-and-run.sh" <<'BUILDER'
#!/usr/bin/env bash
set -euo pipefail
SDK_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# 消费模式由导出入口显式声明：构建证据（指纹/run/清单/HAP 副本）默认写到消费者
# 自己的 build 目录，绝不超过这个冻结包。**不看安装目录名字**，搬移后仍成立；
# 调用方的 CJGUI_BUILD_ARTIFACT_ROOT 仍然优先（显式覆盖）。
export CJGUI_SDK_CONSUMER_MODE=1
exec bash "$SDK_ROOT/runtime/cjgui/platforms/ohos/scripts/build_and_run.sh" "$@"
BUILDER
chmod +x "$SDK/tools/build-and-run.sh"
# 消费者页面漂移检查器（2026-11-10）：框架修复落在模板上，但消费者页面是建项快照；
# 这个只读脚本让消费方自己检查 proxy 文件与页面关键片段是否落后（advisory）。
cat > "$SDK/tools/check-consumer-pages.sh" <<'DRIFT'
#!/usr/bin/env bash
# Read-only: detect consumer page/proxy drift against the framework sources.
# Usage: bash tools/check-consumer-pages.sh <APP_ROOT>
# Exit: 0 clean, 1 drift (advisory), 2 bad input.
set -euo pipefail
SDK_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$SDK_ROOT/runtime/cjgui/platforms/ohos/scripts/check_consumer_pages.sh" "$@"
DRIFT
chmod +x "$SDK/tools/check-consumer-pages.sh"

# 4) 安装说明
cat > "$SDK/README.md" <<'README'
# CJGUI 鸿蒙 SDK（@TAG@）

自绘 CJGUI 框架的鸿蒙平台包：仓颉共同核心 + 鸿蒙窄平台桥（XComponent/OH_Drawing/系统输入）
+ 应用模板 + 建项工具 + 同版公开客户端与 `cjgui-app-dev` 技能。

## 目录

| 路径 | 内容 |
| --- | --- |
| `runtime/cjgui/src` | 平台无关共同核心（布局/组件/场景/状态/共同操作） |
| `runtime/cjgui/shared_operation_core` | 共同操作契约、生成界面协议与 **Python 公开客户端** |
| `runtime/cjgui/platforms/ohos/host_main` | 鸿蒙宿主桥（C++，XComponent/OH_Drawing/系统输入/无障碍投影） |
| `runtime/cjgui/platforms/ohos/arkts` | 平台持有的 ArkTS 辅助（文字代理、无障碍投影层、窗口几何） |
| `runtime/cjgui/platforms/ohos/main_core` | 本包使用的共同核心冻结副本（清单 @CORE12@…） |
| `runtime/cjgui/platforms/ohos/templates/ohos-application` | 应用模板（AppScope/hvigor/entry 骨架） |
| `runtime/cjgui/platforms/ohos/scripts` | 同步/构建/冻结/闭包校验/建项脚本 |
| `runtime/cjgui/skills/cjgui-app-dev` | 同版应用开发技能（含 identify/lookup/feedback） |

## 环境

- DevEco Studio 及 OpenHarmony native SDK（`DEVECO_STUDIO_HOME`）
- 鸿蒙仓颉工具链 `harmonyos-cangjie-26.0.0.105`（`DEVECO_CANGJIE_HOME`）
- 一台可用设备或模拟器（`hdc list targets`）
- Python 3.11+（技能与客户端脚本）

## 建项与运行

```sh
bash tools/create-ohos-application.sh ~/apps/my-cjgui-app --bundle com.example.mine --app-name 我的应用
bash tools/build-and-run.sh ~/apps/my-cjgui-app --core-profile main      # 构建+安装+启动断言
bash tools/build-and-run.sh ~/apps/my-cjgui-app --core-profile main --build-only
python3 runtime/cjgui/skills/cjgui-app-dev/scripts/identify.py --app ~/apps/my-cjgui-app/entry
```

业务代码在 `entry/<app-package>/src`，通过 `entry/src/main/cangjie/ohos_app.cj` 里的一组
`cjguiOhosConsumer*` 接缝函数接入宿主；换业务不需要改 native、不需要改桥。

## 注意

- **消费方页面必须导入 `libcjgui_app.so`**（如 `import { probeRuntime } from 'libcjgui_app.so'`）。
  只导入 `libentry.so` 时，owner 线程 `dlopen` 会因 `libohos.ark_interop.so` 解析失败而装载不了核心；
  常见于自写最小页面。本轮探针应用实测踩中。
- **公开客户端的能力/字段/快照查询需要生成提供者**：`capabilities()`/`fields()`/`snapshot()` 归
  `GET_GENERATED_UI`，而该动作只在应用注册了生成区域（`cjguiOhosConsumerGeneratedRegion` 返回 Some）
  时才出现在可见动作里。纯手写应用据此**不能**授予该 scope——一旦授予，授权自检会失败并统一回
  `unauthorized_caller`（第 29 轮实测）。纯手写应用仍可用客户端**动作调用**（如 `ADVANCE`），
  已实测 `APPLIED=true` 且画面同步。
- **系统深色模式与文字缩放**：页面在 `aboutToAppear` 里读真实 `Configuration.colorMode` /
  `Configuration.fontSizeScale`，调 `entryNapi.setSystemAppearance(mode, scale)` 声明（模板页已带）。
  业务侧用 `cjguiOhosSystemAppearance()`（`cjgui_ohos_transport` 包）读取，样式经
  `cjguiComposableUiStyleWithTextScale(style, ratio)` 或 `theme.withTextScale(ratio)` 换算——
  不要自己乘字号，否则容器高度不跟着长、放大后文字会被 fixedHeight 裁掉。未声明时为 `-1 / 1.0`
  （与旧行为一致）。**业务包不要声明 `foreign func` 直连 entry 桥符号**（跨库未定义符号会让整个
  应用 `dlopen` 失败，第 41 轮实测）。
- **只读界面发现（`GET_UI_STRUCTURE`）**：宿主已默认启用 `connection.enableUiStructureRead(window)`，
  授权作用域里加 `CjguiSharedOperationExternalActionScope("GET_UI_STRUCTURE", ids, true)` 即可让外部客户端
  读取窗口**已提交**的场景（`nodeId|kind|semanticId|label|value|fieldId|action|…|x,y,w,h`）。
  它与 `GET_CONTEXT` 同属只读端点，不需要同名业务动作；未启用提供者回 `ui_structure_unavailable`。
  请求帧是 `PROTOCOL/AUTH/<命令>` 三行，**不带** `END` 终结行（带 END 会被判 `invalid_request`）。
- **SDK 内的框架源是导出时的快照**：改框架后必须重新导出 SDK，再用 SDK 的
  `tools/build-and-run.sh` 构建消费方；否则构建用的是旧快照（本项目实测踩中过：
  渲染器修复已进仓库但 SDK 未重新导出，消费方一直跑旧渲染器）。
- **消费者工程里的 ArkTS 页面与仓颉宿主是"建项快照"，不会被同步覆盖**。模板后续的修复
  （例如结构转移要求的 `Number(target.nodeId)`、系统外观声明 `setSystemAppearance`、宿主每轮
  `cjguiOhosPublishSystemAppearance(...)`）不会自动进入已有工程。用 `bash tools/check-consumer-pages.sh
  <工程根>` 做只读漂移检查（proxy 逐字节比对 + 三个关键片段 + 宿主发布检查）；它报 OK 才说明
  页面/宿主与当前框架一致。
- **表格（`cjguiComposableGrid`）的子节点 id 由 `gridNodeId` 顺序派生**（`row=grid+1+r*stride`、
  `cell=row+1+2c`、`sep=row+2+2c`、表头线在末尾）。同场景的其它节点必须避开这段区间，否则场景
  被判 `duplicate_node_id`（桌面只看到 `start_viewport_duplicate_node_id`，不指出冲突方）。
- **构建证据只写消费者侧**：标准入口把平台指纹与 run 证据写到消费者 `build/cjgui-build-artifacts`
  （可用 `CJGUI_BUILD_ARTIFACT_ROOT` / `CJGUI_FINGERPRINT_OUT` 覆盖），冻结 SDK 包内容不会被改写，
  导出后 `shasum -a 256 -c MANIFEST.sha256` 仍为 0 FAILED。
- 版本边界：平台指纹 `@FINGERPRINT@`；核心冻结清单 `@CORE_SHA@`。
- 签名：SDK 不携带任何签名凭据；设备安装需自备签名配置，模拟器可用未签名包。
- 未包含：macOS/Windows 宿主、历史证据与旧快照构建。
README
python3 - "$SDK/README.md" "$TAG" "$CORE_SHA" "$FINGERPRINT" <<'PY'
import pathlib, sys
path, tag, core_sha, fingerprint = sys.argv[1:5]
doc = pathlib.Path(path)
text = doc.read_text(encoding="utf-8")
text = text.replace("@TAG@", tag).replace("@CORE12@", core_sha[:12])
text = text.replace("@CORE_SHA@", core_sha).replace("@FINGERPRINT@", fingerprint)
doc.write_text(text, encoding="utf-8")
PY

# 5) 身份与清单
{
  echo "sdk_name=$SDK_NAME"
  echo "platform_fingerprint=$FINGERPRINT"
  echo "core_manifest_sha256=$CORE_SHA"
  echo "core_manifest_entries=$(wc -l < "$CORE_PLATFORM/main_core/MANIFEST.sha256" | tr -d ' ')"
  echo "core_metadata_source=$CORE_PLATFORM"
  echo "exported_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "source_revision=$(cd "$REPO_ROOT" && git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "core_frozen_from=${CORE_FROM:-active_tree}"
  if [ -n "$ACCESSIBILITY_FROM" ]; then
    echo "base_sdk_manifest_sha256=$BASE_MANIFEST_SHA"
    echo "accessibility_overlay_path=$ACCESSIBILITY_PATH"
    echo "accessibility_overlay_source=$ACCESSIBILITY_FROM"
    echo "accessibility_overlay_sha256=$ACCESSIBILITY_SHA"
  fi
} > "$SDK/VERSION"
( cd "$SDK" && find . -type f ! -path './MANIFEST.sha256' -print | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done ) > "$SDK/MANIFEST.sha256"

echo "== 内容 =="
du -sh "$SDK" | awk '{print "   体积: "$1}'
echo "   文件: $(wc -l < "$SDK/MANIFEST.sha256" | tr -d ' ')"
echo "   校验: (cd $SDK && shasum -a 256 -c MANIFEST.sha256 >/dev/null && echo OK)"
echo "SDK 导出完成: $SDK"
