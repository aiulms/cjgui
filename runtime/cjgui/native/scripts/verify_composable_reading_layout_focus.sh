#!/usr/bin/env zsh
# bb552038 回归入口：readingLayoutFocusKeepsViewportAcrossFontOnlyReflow
# （阅读布局期间 preserveFocusDuringReadingLayout 保持视口、选区与焦点，不自动显露旧光标）。
#
# 构建图放在固定可复用目录（默认 /private/tmp/cjgui-reading-layout-focus/cj-runtime，
# 用 CJGUI_READING_LAYOUT_FOCUS_CJ_TMPDIR 覆盖），增量复用；最近一次的测试日志和
# 结果留在构建图的 last-run/ 下，每轮其余证据放 mktemp 的全新目录，成功或中断时
# 按归属清理，失败时保留供排查。构建图保留。
#
# 只编译这条回归和它引用的两个测试夹具（主线程 owner 夹具、FakeTextOwner）加全部
# 生产源码：包里别的测试若与在途改动不同步，不应挡住这条入口。
set -eo pipefail

runtime_dir="$(cd "$(dirname "$0")/../.." && pwd)"
output_dir="${CJGUI_READING_LAYOUT_FOCUS_CJ_TMPDIR:-/private/tmp/cjgui-reading-layout-focus/cj-runtime}"
evidence_dir="$(mktemp -d "${TMPDIR:-/tmp}/cjgui-reading-layout-focus-evidence.XXXXXXXX")"
cleanup() { rm -rf "$evidence_dir" || true; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$output_dir" "$evidence_dir"
source /Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3/envsetup.sh
set -u
# 仓颉 1.1.3 链接器读不了 Xcode 27.2 之后新 SDK 的 libSystem.tbd，默认固定到
# CommandLineTools 的 26.5 SDK；可用 CJGUI_READING_LAYOUT_FOCUS_SDKROOT 覆盖。
export SDKROOT="${CJGUI_READING_LAYOUT_FOCUS_SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}"
export CJ_GUI_SDKROOT="$SDKROOT"

python3 - "$runtime_dir" "$evidence_dir/source-lock.json" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

runtime, output = Path(sys.argv[1]), Path(sys.argv[2])
tests = {"src/composable_ui_reading_layout_focus_test.cj",  # the regression itself
         "src/macos_owner_fixture_test.cj",                  # cjguiMacosOwnerTestOrDirect
         "src/text_session_test.cj"}                         # FakeTextOwner
lock = {}
for folder in ("src", "shared_operation_core/src"):
    for path in sorted((runtime / folder).rglob("*.cj")):
        relative = path.relative_to(runtime).as_posix()
        if path.is_symlink() or (path.name.endswith("_test.cj") and relative not in tests):
            continue
        lock[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
missing = sorted(tests - set(lock))
if missing:
    raise SystemExit("test files not found under src/: %s" % missing)
output.write_text(json.dumps(lock, indent=1, sort_keys=True) + "\n")
PY

set +e
python3 "$runtime_dir/native/scripts/verify_cjpm_mac_testing_link.py" \
  --output "$output_dir" \
  --evidence-output "$evidence_dir" \
  --source-lock "$evidence_dir/source-lock.json" \
  --filter readingLayoutFocusKeepsViewportAcrossFontOnlyReflow \
  --collect-failures --keep-build >"$evidence_dir/entry.log" 2>&1
entry_code=$?
set -e
cat "$evidence_dir/entry.log"
if [[ -f "$evidence_dir/cjpm-test-0.log" ]]; then
  cat "$evidence_dir/cjpm-test-0.log"
fi
if (( entry_code != 0 )); then
  preserved="${evidence_dir}-failed"
  mv "$evidence_dir" "$preserved" 2>/dev/null || true
  trap - EXIT
  echo "READING_LAYOUT_FOCUS_ENTRY result=FAIL exit_code=${entry_code} evidence=${preserved}" >&2
  exit "$entry_code"
fi
if ! grep -q 'READING_LAYOUT_FOCUS_PRESERVED accepted=' "$evidence_dir/cjpm-test-0.log"; then
  echo 'reading layout focus test did not emit its preserved-viewport marker' >&2
  exit 1
fi
python3 - "$evidence_dir/result.json" <<'PY'
import json
import sys

result = json.loads(open(sys.argv[1]).read())
if result.get("exit_code") != 0 or result.get("failed_filters"):
    raise SystemExit(f"runner reported failure: exit_code={result.get('exit_code')} "
                     f"failed_filters={result.get('failed_filters')}")
PY
rm -rf "$output_dir/last-run"
mkdir -p "$output_dir/last-run"
cp "$evidence_dir/cjpm-test-0.log" "$evidence_dir/result.json" "$evidence_dir/source-lock.json" "$output_dir/last-run/"
echo "READING_LAYOUT_FOCUS_ENTRY result=PASS graph=${output_dir} last_run=${output_dir}/last-run"
