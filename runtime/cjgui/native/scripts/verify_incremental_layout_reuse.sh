#!/usr/bin/env zsh

# Fixed-binary, platform-free verification for cross-pass layout reuse. Native
# COW and Metal submission are intentionally covered by the normal-app runner,
# not relabelled as layout work here. The sampler invokes one binary once and
# interleaves default/full signatures with opt-in reuse in that same process.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TMP_DIR="${CJGUI_INCREMENTAL_LAYOUT_TMPDIR:-/private/tmp/cjgui-incremental-layout-reuse}"

source "$SCRIPT_DIR/lib_compile_headless_cjgui_probe.sh"
cjgui_compile_headless_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/composable_ui_layout_probe.cj" "$TMP_DIR/composable_ui_incremental_layout_probe"
python3 "$SCRIPT_DIR/incremental_layout_reuse_report.py" \
  --binary "$TMP_DIR/composable_ui_incremental_layout_probe" \
  --samples 30 \
  --output "$TMP_DIR/incremental-layout-reuse-report.json"
printf 'CJGUI_INCREMENTAL_LAYOUT_REPORT=%s\n' "$TMP_DIR/incremental-layout-reuse-report.json"
