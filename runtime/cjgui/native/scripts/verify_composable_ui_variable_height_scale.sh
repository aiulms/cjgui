#!/usr/bin/env zsh

# Compile and run the platform-free variable-height collection scale probe.
# The probe uses ordinary Cangjie text measurement and reports 30 samples per
# scale/case; no native renderer or domain owner is substituted here.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TMP_DIR="${CJGUI_VARIABLE_HEIGHT_SCALE_TMPDIR:-/private/tmp/cjgui-variable-height-scale}"

source "$SCRIPT_DIR/lib_compile_headless_cjgui_probe.sh"
cjgui_compile_headless_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/composable_ui_variable_height_scale_probe.cj" "$TMP_DIR/composable_ui_variable_height_scale_probe"
"$TMP_DIR/composable_ui_variable_height_scale_probe"
