#!/usr/bin/env zsh

# Platform-free TDD probe for the Cangjie composable component/layout/scene
# path. The probe exercises layout and stable input mapping without opening a window.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TMP_DIR="${CJGUI_COMPOSABLE_UI_TMPDIR:-/private/tmp/cjgui-composable-ui-layout}"

source "$SCRIPT_DIR/lib_compile_headless_cjgui_probe.sh"
cjgui_compile_headless_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/composable_ui_layout_probe.cj" "$TMP_DIR/composable_ui_layout_probe"
"$TMP_DIR/composable_ui_layout_probe"
