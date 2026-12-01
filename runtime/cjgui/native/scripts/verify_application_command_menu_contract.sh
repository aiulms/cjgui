#!/usr/bin/env zsh

# Public command-declaration contract.  This deliberately compiles a tiny
# ordinary Cangjie consumer before any platform-menu behaviour is added.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$SCRIPT_DIR/lib_compile_same_package_cjgui_probe.sh"
OUTPUT_DIR="${CJGUI_APPLICATION_COMMAND_MENU_CONTRACT_TMPDIR:-/private/tmp/cjgui-application-command-menu-contract}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
cjgui_compile_same_package_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/application_command_menu_contract_probe.cj" \
  "$OUTPUT_DIR/application_command_menu_contract_probe"

export DYLD_LIBRARY_PATH="$CANGJIE_HOME/runtime/lib/darwin_aarch64_cjnative:${DYLD_LIBRARY_PATH:-}"
"$OUTPUT_DIR/application_command_menu_contract_probe"
