#!/usr/bin/env bash
# 从同版模板创建一个鸿蒙 CJGUI 应用（SDK 的建项入口）。
#
# 用法：
#   bash create_ohos_application.sh <TARGET_DIR> [选项]
#     --bundle <bundleName>      默认 com.example.cjguiapp
#     --app-name <显示名>        默认 "CJGUI 应用"
#     --ability <Ability 名>     默认 EntryAbility
#     --business <DIR>           业务包源码目录（含 cjpm 包源码）；默认用 SDK 附带的
#                                共享示例（examples/settings_counter_application）
#     --business-package <名>    业务包名（默认：有 --business 时必填；否则沿用示例包名）
#     --business-dir <目录名>    业务包在 entry/ 下的目录名（默认 app_application）
#     --transport-port <port>    应用传输端口（默认 7856；同一设备多实例时显式区分）
#     --force                    目标目录非空时仍然覆盖
#
# 生成后：bash <SDK>/tools/build-and-run.sh <TARGET_DIR> --core-profile main
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SDK_ROOT="$(cd "$HERE/../../../../.." && pwd)"
TEMPLATE="$HERE/../templates/ohos-application"

TARGET="${1:-}"
[ -n "$TARGET" ] || { echo "用法: create_ohos_application.sh <TARGET_DIR> [--bundle ...] [--app-name ...]" >&2; exit 2; }
shift || true
BUNDLE="com.example.cjguiapp"
APP_NAME="CJGUI 应用"
ABILITY="EntryAbility"
BUSINESS=""
BUSINESS_PACKAGE=""
BUSINESS_DIR="app_application"
TRANSPORT_PORT="7856"
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bundle) BUNDLE="${2:?}"; shift ;;
    --app-name) APP_NAME="${2:?}"; shift ;;
    --ability) ABILITY="${2:?}"; shift ;;
    --business) BUSINESS="${2:?}"; shift ;;
    --business-package) BUSINESS_PACKAGE="${2:?}"; shift ;;
    --business-dir) BUSINESS_DIR="${2:?}"; shift ;;
    --transport-port) TRANSPORT_PORT="${2:?}"; shift ;;
    --force) FORCE=1 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
  shift
done

[ -d "$TEMPLATE" ] || { echo "模板缺失: $TEMPLATE" >&2; exit 1; }
# --business-dir 会拼进 entry/ 下的递归删除目标。这里先把它约束成**单段目录名**：
# 拒绝绝对路径、任何含分隔符/反斜杠的输入、`.`/`..` 以及字符集之外的名字。
# 错误输入必须在接触目标或邻居文件之前拒绝（越界删除风险，见 REPORT §8.2-1）。
case "$BUSINESS_DIR" in
  ""|.|..) echo "--business-dir 非法（空/./..）: $BUSINESS_DIR" >&2; exit 2 ;;
  */*|*\\*) echo "--business-dir 只允许单段目录名，不接受路径: $BUSINESS_DIR" >&2; exit 2 ;;
  *[!A-Za-z0-9._-]*) echo "--business-dir 只允许字母数字点下划线连字符: $BUSINESS_DIR" >&2; exit 2 ;;
esac
[ -n "$TARGET" ] || { echo "目标目录不能为空" >&2; exit 1; }
[ -n "$BUNDLE" ] || { echo "bundleName 不能为空" >&2; exit 1; }
case "$BUNDLE" in
  *[!a-zA-Z0-9._]*) echo "bundleName 只允许字母数字点下划线: $BUNDLE" >&2; exit 1 ;;
esac
case "$TRANSPORT_PORT" in
  ''|*[!0-9]*) echo "--transport-port 必须是整数: $TRANSPORT_PORT" >&2; exit 2 ;;
esac
if [ "$TRANSPORT_PORT" -lt 1024 ] || [ "$TRANSPORT_PORT" -gt 65535 ]; then
  echo "--transport-port 必须在 1024..65535: $TRANSPORT_PORT" >&2; exit 2
fi
if [ -d "$TARGET" ] && [ -n "$(ls -A "$TARGET" 2>/dev/null)" ] && [ "$FORCE" != "1" ]; then
  echo "目标目录非空: ${TARGET}（需要覆盖请加 --force）" >&2; exit 1
fi
if [ -n "$BUSINESS" ]; then
  [ -d "$BUSINESS" ] || { echo "业务目录不存在: $BUSINESS" >&2; exit 1; }
  [ -n "$BUSINESS_PACKAGE" ] || { echo "--business 需要同时给 --business-package" >&2; exit 2; }
fi
[ -n "$BUSINESS_PACKAGE" ] || BUSINESS_PACKAGE="cjgui_settings_counter_application"

mkdir -p "$TARGET"
# 规范成物理绝对路径：后续拼接/删除都在真实目录下进行（符号链接已由 cd -P 展开）。
TARGET="$(cd "$TARGET" && pwd -P)"
echo "== 1/4 复制模板 =="
rsync -a "$TEMPLATE/" "$TARGET/"

echo "== 2/4 应用身份 =="
python3 - "$TARGET" "$TRANSPORT_PORT" <<'PY'
import pathlib, sys
target, port = sys.argv[1:3]
host = pathlib.Path(target) / "entry/src/main/cangjie/ohos_app.cj"
text = host.read_text(encoding="utf-8")
if "7856" not in text:
    raise SystemExit("host template does not contain default transport port")
host.write_text(text.replace("7856", port), encoding="utf-8")
print(f"   transport_port={port}")
PY
python3 - "$TARGET" "$BUNDLE" "$APP_NAME" "$ABILITY" <<'PY'
import json, pathlib, sys
target, bundle, app_name, ability = sys.argv[1:5]
root = pathlib.Path(target)

def edit(path, mutate):
    p = root / path
    text = p.read_text(encoding="utf-8")
    p.write_text(mutate(text), encoding="utf-8")

edit("AppScope/app.json5", lambda t: t.replace('"bundleName": "com.example.cjguiapp"', f'"bundleName": "{bundle}"'))

def app_strings(text):
    data = json.loads(text)
    for entry in data.get("string", []):
        if entry.get("name") == "app_name":
            entry["value"] = app_name
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"
edit("AppScope/resources/base/element/string.json", app_strings)

def module_strings(text):
    data = json.loads(text)
    for entry in data.get("string", []):
        if entry.get("name") == "EntryAbility_label":
            entry["value"] = app_name
        elif entry.get("name") == "module_desc":
            entry["value"] = app_name
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"
edit("entry/src/main/resources/base/element/string.json", module_strings)
print(f"   bundle={bundle} app_name={app_name}")
PY

echo "== 3/4 业务包 =="
if [ -n "$BUSINESS" ]; then
  # 防御第二层：TARGET 已在 mkdir 后规范成物理绝对路径，BUSINESS_DIR 是单段名；
  # 仍拒绝 entry/ 或目标目录是符号链接的情况，避免删除被链接引到项目之外。
  ENTRY_DIR="$TARGET/entry"
  mkdir -p "$ENTRY_DIR"
  if [ -L "$ENTRY_DIR" ] || [ -L "$ENTRY_DIR/$BUSINESS_DIR" ]; then
    echo "拒绝在符号链接下建业务目录: $ENTRY_DIR/$BUSINESS_DIR" >&2; exit 3
  fi
  rm -rf "$TARGET/entry/$BUSINESS_DIR"
  mkdir -p "$TARGET/entry/$BUSINESS_DIR/src"
  if [ -f "$BUSINESS/ohos/business-files.txt" ]; then
    : > "$TARGET/entry/$BUSINESS_DIR/src/.business-empty"
    rm -f "$TARGET/entry/$BUSINESS_DIR/src/.business-empty"
    while IFS= read -r rel; do
      [ -n "$rel" ] || continue
      cp "$BUSINESS/$rel" "$TARGET/entry/$BUSINESS_DIR/src/$(basename "$rel")"
    done < "$BUSINESS/ohos/business-files.txt"
    echo "   业务源码: 按 ohos/business-files.txt 复制 $(wc -l < "$BUSINESS/ohos/business-files.txt" | tr -d ' ') 个文件"
  else
    rsync -a --exclude 'target' --exclude 'build' --exclude '*_test.cj' "$BUSINESS/" "$TARGET/entry/$BUSINESS_DIR/src/"
  fi
  if [ -f "$BUSINESS/ohos/ohos_consumer_seam.cj" ]; then
    cp "$BUSINESS/ohos/ohos_consumer_seam.cj" "$TARGET/entry/$BUSINESS_DIR/src/ohos_consumer_seam.cj"
    echo "   鸿蒙接缝: $BUSINESS/ohos/ohos_consumer_seam.cj"
  fi
  cat > "$TARGET/entry/cjgui_consumer.business" <<DECL
# 项目自持业务包：框架同步只生成清单，不覆盖这里的源码。
app_dir=$BUSINESS_DIR
app_package=$BUSINESS_PACKAGE
DECL
  echo "   业务源码: $BUSINESS -> entry/$BUSINESS_DIR/src（包 ${BUSINESS_PACKAGE}）"
else
  echo "   使用 SDK 附带的共享示例业务（sync 时由框架入口复制）"
fi
# 模块清单里的业务依赖 + 宿主文件里的业务包导入（只有显式换业务时才改）
if [ -n "$BUSINESS" ]; then
python3 - "$TARGET" "$BUSINESS_DIR" "$BUSINESS_PACKAGE" <<'PY'
import pathlib, sys
target, business_dir, business_package = sys.argv[1:4]
root = pathlib.Path(target)
toml = root / "entry/cjpm.toml"
text = toml.read_text(encoding="utf-8")
lines = []
for line in text.splitlines():
    if "cjgui_settings_counter_application" in line and line.strip().startswith("cjgui_settings_counter_application"):
        lines.append(f"  {business_package} = {{ path = \"./{business_dir}\" }}")
    else:
        lines.append(line)
toml.write_text("\n".join(lines) + "\n", encoding="utf-8")

host = root / "entry/src/main/cangjie/ohos_app.cj"
htext = host.read_text(encoding="utf-8")
htext = htext.replace("import cjgui_settings_counter_application.*", f"import {business_package}.*")
host.write_text(htext, encoding="utf-8")
print(f"   模块依赖: {business_package} -> ./{business_dir}")
PY
else
  echo "   模块依赖保持默认共享示例：cjgui_settings_counter_application -> ./settings_counter_application"
fi

echo "== 4/4 完成 =="
cat > "$TARGET/CJGUI-APP.md" <<EOF
# $APP_NAME

由 CJGUI 鸿蒙 SDK 建项（bundle \`$BUNDLE\`，ability \`$ABILITY\`）。

- 业务代码：\`entry/$BUSINESS_DIR/src\`（包 \`$BUSINESS_PACKAGE\`）
- 宿主接线：\`entry/src/main/cangjie/ohos_app.cj\` 只调用 \`cjguiOhosConsumer*\` 接缝函数
- 构建/运行：\`bash <SDK>/tools/build-and-run.sh $TARGET --core-profile main\`
- 只读诊断：\`python3 <SDK>/runtime/cjgui/skills/cjgui-app-dev/scripts/identify.py --app $TARGET/entry\`
EOF
# 技能触发入口：把带边界的 CJGUI 规则块写进新项目根 AGENTS.md（宿主普遍读取的项目规则）。
# 仅路由，详细方法仍来自 SKILL.md；不写用户全局 memory、不改宿主配置。
SKILL_DIR="$HERE/../../../skills/cjgui-app-dev"
if [ -f "$SKILL_DIR/scripts/activate.py" ]; then
  if python3 "$SKILL_DIR/scripts/activate.py" --project "$TARGET" --skill "$SKILL_DIR" >/dev/null 2>&1; then
    echo "   技能入口: $TARGET/AGENTS.md（指向包内 skills/cjgui-app-dev）"
  else
    echo "   技能入口未写入（可手动运行: python3 $SKILL_DIR/scripts/activate.py --project \"$TARGET\" --skill \"$SKILL_DIR\"）" >&2
  fi
else
  echo "   技能入口: 未找到 $SKILL_DIR/scripts/activate.py（跳过）" >&2
fi
echo "   应用已生成: $TARGET"
echo "   下一步: bash $SDK_ROOT/tools/build-and-run.sh \"$TARGET\" --core-profile main"
