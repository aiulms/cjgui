#!/usr/bin/env zsh
# B(2026-09-28) 透明滚轮列窗口级消费验收：普通容器声明 wheelScrollable 后
# 由框架按已接受几何路由滚轮，资格/位移/裁剪变化更新 accepted 输入投影，
# 撞号候选保持旧事实。
#
# 消费者 = probe/composable_ui_wheel_region_probe.cj（独立普通消费者，不依赖
# 产品与 Markdown）。它用真实窗口 + native 只读钩子断言 7 组事实，逐组打印
# CJGUI_WHEEL_REGION_* 行；本脚本按行校验（缺行即失败，不只 grep 一个布尔）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$SCRIPT_DIR/lib_compile_same_package_cjgui_probe.sh"
OUTPUT_DIR="${CJGUI_WHEEL_REGION_TMPDIR:-/private/tmp/cjgui-wheel-region}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
cjgui_compile_same_package_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/composable_ui_wheel_region_probe.cj" \
  "$OUTPUT_DIR/composable_ui_wheel_region_probe" --testing

export DYLD_LIBRARY_PATH="$CANGJIE_HOME/runtime/lib/darwin_aarch64_cjnative:${DYLD_LIBRARY_PATH:-}"
( cd "$RUNTIME_DIR/resources" && "$OUTPUT_DIR/composable_ui_wheel_region_probe" ) | tee "$OUTPUT_DIR/probe.log"

grep -q '^CJGUI_WHEEL_REGION_BASELINE .*geometry=true owner_none=true$' "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_ELIGIBLE .*is_scroll_area=0 wheel=1 .*restaged=true owner_ok=true$' "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_MOVED .*new_owner=2 old_owner=0 .*restaged=true moved=true sibling_kept=true new_ok=true old_quiet=true$' \
  "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_CLIPPED .*clip_height=120 inside=2 outside=0 .*restaged=true clip_ok=true inside_ok=true outside_quiet=true$' \
  "$OUTPUT_DIR/probe.log"
grep -q "^CJGUI_WHEEL_REGION_REFUSED reason='duplicate_node_id' .*owner=2 kept=true\$" "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_IDLE .*quiet=true$' "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_DISPATCH .*last_node=2 .*events=1 .*sibling_quiet=true$' "$OUTPUT_DIR/probe.log"
grep -q '^CJGUI_WHEEL_REGION_PROBE passed=true$' "$OUTPUT_DIR/probe.log"
echo "PASSED composable ui wheel region output=$OUTPUT_DIR"
