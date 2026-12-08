# rule-set starter（Linux 建项入口）

Linux 单窗规则集编辑器：规则列表、草稿表单、新建/应用/撤销/重做、原子保存与从磁盘重开，
全部经由共享的 `CjguiRuleSetEditingDomain`（与 macOS 规则集应用同一业务域）。窗口只投影快照
并路由人的意图，不保存第二份规则。

## 建项

```bash
runtime/cjgui/platforms/linux/scripts/create_linux_application.sh rule-set \
  /abs/path/to/new-application --framework /abs/path/to/runtime/cjgui
```

## 构建与启动

```bash
cd /abs/path/to/new-application
export CJGUI_CANGJIE_TOOLCHAIN=/abs/path/to/cangjie/envsetup.sh
./run.sh run -- --rules /abs/path/to/rules.cjgui-rules
```

启动后 stdout 打印 `CJGUI_RULE_SET_READY records=… path=…`。关闭时打印
`CJGUI_RULE_SET_CLOSED version=… records=…`。

## 行为

- 左侧列表来自 `domain.snapshot().records`；点击选择规则，右侧显示该规则的草稿字段
  （名称、启用、保留天数、排除类型、备注）。
- 「新增」走 `createRecordFromHuman`；「应用草稿」走 `applySelectedDraftFromHuman`；
  「撤销」「重做」走 `undoFromHuman`/`redoFromHuman`。
- 「保存」走 `saveAsFromHuman(路径)`（域的另存目标已存在时按域规则拒绝）；
  「打开」走 `openFromHuman(路径)`。
- 关闭时若有未保存内容且没有保存路径，拒绝关闭并提示先保存。
