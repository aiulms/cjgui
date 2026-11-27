#!/usr/bin/env bash
# 从明确的共同候选重新冻结 `platforms/ohos/main_core`（OHOS main profile 输入闭包）。
#
# 为什么需要它：`main_core/` 是「受清单约束的构建副本」，它的内容必须逐字节
# 等于共同源，才能让 HAP 的 `core_profile=main` 真正代表同源编译。历史上
# 冻结是手工复制的，清单、ABI 头与 revision 容易各自漂移；本入口把整件事
# 做成一次可重现、可验证的原子操作。
#
# 用法：
#   bash freeze_main_core.sh            # 重新冻结（镜像源 → 生成 ABI 头 → 重建清单）
#   bash freeze_main_core.sh --check    # 只校验当前冻结是否等于共同源，不写任何文件
#
# 来源（可用环境变量显式绑定其它候选）：
#   CJGUI_MAIN_SRC         默认 <repo>/runtime/cjgui/src
#   CJGUI_SHARED_CORE_SRC  默认 <repo>/runtime/cjgui/shared_operation_core/src
#
# 关注的边界：
#   - 只镜像仓颉源码（*.cj）与两个清单文件；不带走 target/build，也不删主树。
#   - ABI 头由 `gen_main_header.py` 从 canonical native 头 + OHOS supplement 生成，
#     不手工编辑；头变化会让消费方渲染器重编（fail closed）。
#   - 清单按路径排序，含 src/、shared_operation_core/src/、头与两张 TOML/lock
#     清单；`shasum -c` 全项通过才算冻结成立。
#   - SOURCE_REVISION.txt 第一行仍是 git revision（供报告引用），后面追加
#     实际工作区身份（脏工作区时不能只凭 revision 声称同源）。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PLATFORM="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$PLATFORM/../../../.." && pwd)"
MAIN_CORE="$PLATFORM/main_core"

SRC="${CJGUI_MAIN_SRC:-$REPO_ROOT/runtime/cjgui/src}"
SHARED="${CJGUI_SHARED_CORE_SRC:-$REPO_ROOT/runtime/cjgui/shared_operation_core/src}"

MODE="write"
case "${1:-}" in
  "") ;;
  --check) MODE="check" ;;
  *) echo "未知参数: $1（只接受 --check）" >&2; exit 2 ;;
esac

[ -d "$SRC" ] || { echo "缺少共同核心源: $SRC" >&2; exit 1; }
[ -d "$SHARED" ] || { echo "缺少共享操作核心源: $SHARED" >&2; exit 1; }
[ -f "$SHARED/shared_operation_contract.cj" ] || {
  echo "共享操作核心来源不完整（缺 shared_operation_contract.cj）: $SHARED" >&2; exit 1; }
[ -d "$MAIN_CORE" ] || { echo "缺少冻结目录: $MAIN_CORE" >&2; exit 1; }

count_cj() { find "$1" -name '*.cj' -type f | wc -l | tr -d ' '; }
echo "来源核心 .cj: $(count_cj "$SRC")  共享核心 .cj: $(count_cj "$SHARED")"

build_manifest() {
  # 参数：输出文件。**从共同源**算哈希、按冻结目录的路径布局记录，再按路径排序。
  # 历史缺陷（第 33 轮发现）：旧实现 `cd "$MAIN_CORE"` 后对自己的文件算哈希，
  # `--check` 因此永远自证一致，从不与共同源比较——冻结清单无法证明同源。
  local out="$1"
  (
    {
      ( cd "$SRC" && find . -type f -name '*.cj' -print | sed 's#^\./##' | while IFS= read -r p; do
          [ -f "$SRC/$p" ] || { echo "来源条目缺失: $p" >&2; exit 1; }
          printf '%s  src/%s\n' "$(shasum -a 256 "$SRC/$p" | awk '{print $1}')" "$p"
        done )
      ( cd "$SHARED" && find . -type f -name '*.cj' -print | sed 's#^\./##' | while IFS= read -r p; do
          [ -f "$SHARED/$p" ] || { echo "共享来源条目缺失: $p" >&2; exit 1; }
          printf '%s  shared_operation_core/src/%s\n' "$(shasum -a 256 "$SHARED/$p" | awk '{print $1}')" "$p"
        done )
      ( cd "$MAIN_CORE" && for p in cjgui_internal_renderer.h ohos_abi_supplement.h cjpm.toml cjpm.lock; do
          [ -f "$p" ] || { echo "清单条目缺失: $p" >&2; exit 1; }
          shasum -a 256 "$p"
        done )
    } | LC_ALL=C sort -k2
  ) > "$out"
}

verify_manifest() {
  ( cd "$MAIN_CORE" && shasum -a 256 -c MANIFEST.sha256 >/dev/null )
}

write_revision() {
  local rev dirty
  rev="$(cd "$REPO_ROOT" && git rev-parse HEAD 2>/dev/null || echo unknown)"
  if [ -n "$(cd "$REPO_ROOT" && git status --porcelain -- runtime/cjgui/src runtime/cjgui/shared_operation_core runtime/cjgui/native 2>/dev/null)" ] \
     || [ -n "$(cd "$REPO_ROOT" && git status --porcelain --untracked-files=normal -- runtime/cjgui/src runtime/cjgui/shared_operation_core runtime/cjgui/native 2>/dev/null)" ]; then
    dirty="working-tree-differs"
  else
    dirty="clean"
  fi
  {
    echo "$rev"
    echo "frozen at $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "source=$SRC"
    echo "shared_source=$SHARED"
    echo "source_state=$dirty"
    echo "source_cj=$(count_cj "$SRC")"
    echo "shared_cj=$(count_cj "$SHARED")"
    echo "manifest_sha256=$(shasum -a 256 "$MAIN_CORE/MANIFEST.sha256" | awk '{print $1}')"
  } > "$MAIN_CORE/SOURCE_REVISION.txt"
}

if [ "$MODE" = "check" ]; then
  [ -f "$MAIN_CORE/MANIFEST.sha256" ] || { echo "缺少冻结清单" >&2; exit 1; }
  verify_manifest || { echo "冻结清单自校验失败（文件被改动或丢失）" >&2; exit 1; }
  TMP="$(mktemp -t cjgui-manifest-check.XXXXXX)"
  trap 'rm -f "$TMP"' EXIT
  build_manifest "$TMP"
  if ! diff -q "$TMP" "$MAIN_CORE/MANIFEST.sha256" >/dev/null; then
    echo "冻结与共同源不一致（以下条目不同）:" >&2
    diff "$TMP" "$MAIN_CORE/MANIFEST.sha256" | head -40 >&2
    exit 1
  fi
  echo "冻结一致: $(wc -l < "$MAIN_CORE/MANIFEST.sha256" | tr -d ' ') 项，$(shasum -a 256 "$MAIN_CORE/MANIFEST.sha256" | awk '{print $1}')"
  exit 0
fi

echo "== 1/4 镜像共同核心源 =="
mkdir -p "$MAIN_CORE/src" "$MAIN_CORE/shared_operation_core/src"
# 精确镜像（--delete 只删多出来的文件），不触碰 target/build 下的构建产物。
rsync -a --delete --exclude 'target' --exclude 'build' "$SRC/" "$MAIN_CORE/src/"
rsync -a --delete --exclude 'target' --exclude 'build' "$SHARED/" "$MAIN_CORE/shared_operation_core/src/"

echo "== 2/4 生成 OHOS ABI 头（canonical + supplement）=="
python3 "$HERE/gen_main_header.py"

echo "== 3/4 重建冻结清单 =="
build_manifest "$MAIN_CORE/MANIFEST.sha256.new"
mv "$MAIN_CORE/MANIFEST.sha256.new" "$MAIN_CORE/MANIFEST.sha256"
verify_manifest || { echo "新清单自校验失败" >&2; exit 1; }

echo "== 4/4 记录来源身份 =="
write_revision

echo "冻结完成:"
echo "  清单: $(shasum -a 256 "$MAIN_CORE/MANIFEST.sha256" | awk '{print $1}')  ($(wc -l < "$MAIN_CORE/MANIFEST.sha256" | tr -d ' ') 项)"
echo "  revision: $(head -1 "$MAIN_CORE/SOURCE_REVISION.txt")"
echo "  源: $SRC"
