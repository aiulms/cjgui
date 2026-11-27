#!/usr/bin/env bash
# Consumer ArkTS page drift check (read-only; never modifies the consumer).
#
# Why (2026-11-10, round 52): framework fixes usually land in the TEMPLATE
# (entry/src/main/ets/pages/Index.ets and proxy/*.ets), but a consumer project
# keeps a SNAPSHOT of those files taken at creation time. sync_platform.sh only
# syncs framework-owned core/host directories, so an existing consumer can keep
# the old page forever -- that is exactly how the interleaved-IME defect
# survived (template coerced target.nodeId to a number; the consumer page did
# not, so native read nodeId=0 and refused the structural transfer).
#
# Checks:
#   1. framework-owned proxy files: byte-compare against platforms/ohos/arkts;
#   2. page snippets the template needs for correctness (missing = drift).
#
# Usage: bash check_consumer_pages.sh <APP_ROOT>
# Exit: 0 = clean, 1 = drift (advisory), 2 = bad input.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PLATFORM="$(cd "$HERE/.." && pwd)"
ARKTS="$PLATFORM/arkts"

APP="${1:-}"
if [ -z "$APP" ]; then echo "usage: bash check_consumer_pages.sh <APP_ROOT>" >&2; exit 2; fi
if [ ! -d "$APP/entry/src/main/ets" ]; then echo "not a CJGUI consumer project: $APP" >&2; exit 2; fi

DRIFT=0
ETS="$APP/entry/src/main/ets"

for name in cjgui-text-proxy.ets cjgui-text-menu.ets cjgui-accessibility.ets cjgui-window-geometry.ets; do
  src="$ARKTS/$name"
  dst="$ETS/proxy/$name"
  if [ ! -f "$src" ]; then continue; fi
  if [ ! -f "$dst" ]; then
    echo "DRIFT missing  proxy/$name (framework-owned file absent in consumer)"
    DRIFT=1
    continue
  fi
  if ! cmp -s "$src" "$dst"; then
    echo "DRIFT differs  proxy/$name (consumer copy lags the framework source)"
    DRIFT=1
  fi
done

check_pattern() {
  local file pattern message
  file="$1"
  pattern="$2"
  message="$3"
  if [ ! -f "$ETS/$file" ]; then
    echo "DRIFT missing  $file ($message)"
    DRIFT=1
    return
  fi
  if ! grep -qF "$pattern" "$ETS/$file"; then
    echo "DRIFT pattern  $file lacks [$pattern] ($message)"
    DRIFT=1
  fi
}

check_pattern "pages/Index.ets" "Number(target.nodeId)" \
  "structural-transfer authority needs a numeric nodeId; a decimal string reads as 0 and the transfer is refused"
check_pattern "pages/Index.ets" "CjguiAccessibilityOverlay()" \
  "accessibility projection not mounted; a screen reader sees only the XComponent"
check_pattern "pages/Index.ets" "setSystemAppearance(" \
  "system appearance (dark mode / text scale) never declared; the app ignores system settings"

# The consumer Cangjie host is also a creation-time snapshot: without the publish call the
# platform package keeps its default (-1 / 1.0) and the app never follows system appearance.
check_host_pattern() {
  local pattern message
  pattern="$1"
  message="$2"
  if [ ! -f "$APP/entry/src/main/cangjie/ohos_app.cj" ]; then
    echo "DRIFT missing  entry/src/main/cangjie/ohos_app.cj ($message)"
    DRIFT=1
    return
  fi
  if ! grep -qF "$pattern" "$APP/entry/src/main/cangjie/ohos_app.cj"; then
    echo "DRIFT host     ohos_app.cj lacks [$pattern] ($message)"
    DRIFT=1
  fi
}

check_host_pattern "cjguiOhosPublishSystemAppearance(" \
  "host never publishes the system appearance declaration; the app ignores dark mode / text scale"

if [ "$DRIFT" = "0" ]; then
  echo "OK no drift: $APP"
  exit 0
fi
echo "hint: proxy files can be copied from the framework arkts/ directory; merge page snippets by hand (the framework does not overwrite application pages)."
exit 1
