#!/usr/bin/env zsh
set -euo pipefail

CJGUI_MACOS_APP_BUNDLE_NAME='CJGUIPrototypeHost'
CJGUI_MACOS_APP_EXECUTABLE_NAME='CJGUIPrototypeHost'
CJGUI_MACOS_APP_IDENTIFIER='org.cjgui.prototype-host'
CJGUI_MACOS_APP_DISPLAY_NAME='CJGUI 通用原型宿主'

# 随包交付的原型模板与公开模型工具（AI 原型工作流）。
# 模板：blank-form 为空白起点；三个示例由内置项目派生（不含使用者的 session 文件）。
# 模型工具：与 shared_operation_core 同源的公开客户端子集 + readback 读回工具。
# CJGUI_APP_DIR 由 run_macos_application.sh 在 source 本配置前导出（应用根目录）。
typeset -g PROTOTYPE_RESOURCE_STAGING="${CJGUI_APP_DIR}/.cjgui/bundle-resources"
rm -rf "$PROTOTYPE_RESOURCE_STAGING"
mkdir -p "$PROTOTYPE_RESOURCE_STAGING/prototype-templates/blank-form" \
  "$PROTOTYPE_RESOURCE_STAGING/prototype-templates/blank-list" \
  "$PROTOTYPE_RESOURCE_STAGING/model-tools"
cp "${CJGUI_APP_DIR}/templates/blank-form/prototype.json" \
  "$PROTOTYPE_RESOURCE_STAGING/prototype-templates/blank-form/"
cp "${CJGUI_APP_DIR}/templates/blank-list/prototype.json" \
  "$PROTOTYPE_RESOURCE_STAGING/prototype-templates/blank-list/"
for sample in settings:settings-form assets:assets-list materials:materials-cards; do
  source_project="${CJGUI_APP_DIR}/projects/${sample%%:*}"
  template_id="${sample##*:}"
  template_dir="$PROTOTYPE_RESOURCE_STAGING/prototype-templates/${template_id}"
  mkdir -p "$template_dir"
  cp "$source_project/prototype.json" "$template_dir/prototype.json"
  for entry in data ui assets; do
    if [[ -d "$source_project/$entry" ]]; then
      cp -R "$source_project/$entry" "$template_dir/$entry"
    fi
  done
done
# 使用者状态与会话备份不进模板；模板复制成使用者自己的项目后从零开始。
find "$PROTOTYPE_RESOURCE_STAGING" -name 'session.json*' -delete
find "$PROTOTYPE_RESOURCE_STAGING" -name '.DS_Store' -delete
find "$PROTOTYPE_RESOURCE_STAGING" -name '._*' -delete
shared_core="${CJGUI_APP_DIR}/../../shared_operation_core"
for tool in cjgui_generated_edit.py cjgui_generated_client.py client.py cjgui_ui_document.py; do
  cp "${shared_core}/${tool}" "$PROTOTYPE_RESOURCE_STAGING/model-tools/${tool}"
done
cp "${CJGUI_APP_DIR}/tools/model-tools-readback.py" "$PROTOTYPE_RESOURCE_STAGING/model-tools/readback.py"
cp "${CJGUI_APP_DIR}/tools/MODEL-TOOLS-README.md" "$PROTOTYPE_RESOURCE_STAGING/model-tools/README.md"

CJGUI_MACOS_APP_RESOURCES=(
  "${PROTOTYPE_RESOURCE_STAGING}/prototype-templates::prototype-templates"
  "${PROTOTYPE_RESOURCE_STAGING}/model-tools::model-tools"
)
