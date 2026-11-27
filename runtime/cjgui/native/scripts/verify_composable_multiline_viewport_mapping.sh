#!/usr/bin/env zsh
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
runtime_dir="$(cd "$script_dir/../.." && pwd)"
sdkroot_path="${CJGUI_SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk}"
owned_tmp=0
if [[ -z "${CJGUI_VIEWPORT_MAPPING_TMPDIR:-}" ]]; then
  output_dir="$(mktemp -d /private/tmp/cjgui-viewport-mapping.XXXXXX)"
  owned_tmp=1
else
  output_dir="$CJGUI_VIEWPORT_MAPPING_TMPDIR"
fi
# 自建临时目录在成功/失败/取消时都回收；调用者显式指定的目录不删。
# 二进制身份先打印到 stderr，由调用者日志留存后再回收目录。
cleanup() {
  if [[ "$owned_tmp" == 1 ]]; then
    rm -rf "$output_dir"
  fi
}
trap cleanup EXIT INT TERM

if [[ ! -d "$sdkroot_path" ]]; then
  print -u2 "cjgui viewport mapping test: unavailable SDKROOT=$sdkroot_path"
  exit 2
fi

mkdir -p "$output_dir"
clang -fobjc-arc -fno-objc-msgsend-selector-stubs -fmodules -fstack-protector-strong \
  -isysroot "$sdkroot_path" -mmacosx-version-min=12.0 \
  "$runtime_dir/native/tests/composable_multiline_viewport_mapping_test.m" \
  "$runtime_dir/native/cjgui_native_bridge.m" \
  "$runtime_dir/native/cjgui_async_multiline_measure.m" \
  -framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -lobjc \
  -o "$output_dir/composable_multiline_viewport_mapping_test"
shasum -a 256 "$output_dir/composable_multiline_viewport_mapping_test" >&2
"$output_dir/composable_multiline_viewport_mapping_test"