#!/usr/bin/env zsh

# One real Undo across a sealed structural body edit (feedback 3fc47188).
# A menu action applied its edit while the original A is still installed; the
# first real Cmd+Z must wait for that same transaction's B and reach the owner
# exactly once, and a document switch must retire it with zero writes.
#
# Builds the production renderer with the production test and runs it. The test
# briefly makes its own window key. Set CJGUI_STRUCTURAL_HISTORY_TEST_SOURCE to
# another native source root (a renderer, its header and the two bridge files)
# to run the same test against that renderer.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
runtime_dir="$(cd "$script_dir/../.." && pwd)"
native_dir="${CJGUI_STRUCTURAL_HISTORY_TEST_SOURCE:-$runtime_dir/native}"
sdkroot_path="${CJ_GUI_SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk}"
output_dir="$(mktemp -d /private/tmp/cjgui-structural-history.XXXXXX)"

# This run owns its output directory: retire it on success, failure or interruption.
trap 'rm -rf "$output_dir"' EXIT INT TERM

if [[ ! -d "$sdkroot_path" ]]; then
  print -u2 "cjgui structural history test: unavailable SDKROOT=$sdkroot_path"
  exit 2
fi

print -u2 "cjgui structural history test: native source=$native_dir renderer_sha256=$(shasum -a 256 "$native_dir/cjgui_internal_renderer.m" | cut -d ' ' -f 1)"
clang -O2 -fobjc-arc -fno-objc-msgsend-selector-stubs -fstack-protector-strong \
  -isysroot "$sdkroot_path" -mmacosx-version-min=12.0 \
  "$native_dir/tests/composable_structural_history_once_production_test.m" \
  "$native_dir/cjgui_native_bridge.m" \
  "$native_dir/cjgui_async_multiline_measure.m" \
  -framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -lobjc \
  -o "$output_dir/composable_structural_history_once_test"
"$output_dir/composable_structural_history_once_test"
