#!/usr/bin/env zsh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNTIME_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$SCRIPT_DIR/lib_compile_same_package_cjgui_probe.sh"
OUTPUT_DIR="${CJGUI_POINTER_CAPTURE_TMPDIR:-/private/tmp/cjgui-pointer-capture-lifecycle}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
cjgui_compile_same_package_probe "$RUNTIME_DIR" "$RUNTIME_DIR/probe/pointer_capture_lifecycle_probe.cj" \
  "$OUTPUT_DIR/pointer_capture_lifecycle_probe" --testing

export DYLD_LIBRARY_PATH="$CANGJIE_HOME/runtime/lib/darwin_aarch64_cjnative:${DYLD_LIBRARY_PATH:-}"
"$OUTPUT_DIR/pointer_capture_lifecycle_probe" | tee "$OUTPUT_DIR/probe.log"
if ! rg -q '^CJGUI_POINTER_CAPTURE_LOAD condition=low_frequency samples=30 ' "$OUTPUT_DIR/probe.log" ||
  ! rg -q '^CJGUI_POINTER_CAPTURE_LOAD condition=burst samples=30 ' "$OUTPUT_DIR/probe.log"; then
  print -u2 -- "pointer capture verifier: missing 30-sample continuous-load evidence"
  exit 1
fi
if ! rg -q '^pointer capture probe: pointer_control_focus_and_application_key_dispatch=passed ' "$OUTPUT_DIR/probe.log"; then
  print -u2 -- "pointer capture verifier: missing direct-and-application key-route evidence"
  exit 1
fi
if ! rg -q '^CJGUI_POINTER_CAPTURE_KEY_ROUTE direct_status=0 direct_node=9101 direct_owner_adjustments=1 application_status=0 application_node=9101 application_route_flags=31 application_owner_adjustments=2 passed=true$' "$OUTPUT_DIR/probe.log"; then
  print -u2 -- "pointer capture verifier: application responder-chain evidence is incomplete"
  exit 1
fi
if [[ "$(rg -c '^CJGUI_POINTER_CAPTURE_SAMPLE condition=low_frequency ' "$OUTPUT_DIR/probe.log")" != "30" ]] ||
  [[ "$(rg -c '^CJGUI_POINTER_CAPTURE_SAMPLE condition=burst ' "$OUTPUT_DIR/probe.log")" != "30" ]]; then
  print -u2 -- "pointer capture verifier: incomplete continuous-load sample set"
  exit 1
fi
