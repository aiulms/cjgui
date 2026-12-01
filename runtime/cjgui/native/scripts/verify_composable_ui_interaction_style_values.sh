#!/usr/bin/env zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROBE="$RUNTIME_DIR/probe/composable_ui_interaction_style_value_probe.cj"
OUTPUT_DIR="${CJGUI_INTERACTION_STYLE_VALUE_TMPDIR:-/private/tmp/cjgui-interaction-style-values}"
mkdir -p "$OUTPUT_DIR"
source "$SCRIPT_DIR/lib_compile_headless_cjgui_probe.sh"
cjgui_compile_headless_probe "$RUNTIME_DIR" "$PROBE" "$OUTPUT_DIR/interaction_style_value_probe"   >"$OUTPUT_DIR/compile.log" 2>&1
"$OUTPUT_DIR/interaction_style_value_probe" >"$OUTPUT_DIR/result" 2>&1
cat "$OUTPUT_DIR/result"
print -- "CJGUI_INTERACTION_STYLE_VALUE_VERIFY probe=1 headless_package=1"
